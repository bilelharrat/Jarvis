import Foundation
import Network

/// One end of a byte stream the relay tunnel copies: the local connection URLSession made,
/// or the WebSocket to askeden.com (fakes in tests).
protocol RelaySocket: AnyObject, Sendable {
    /// The next bytes (at most 64 KiB), or nil once this end has closed.
    func receive() async throws -> Data?
    func send(_ data: Data) async throws
    /// Closes it, and ends any receive waiting on it.
    func close()
}

/// Copies bytes both ways between two sockets until either end closes or fails, then closes
/// both. Nothing is read or changed on the way: it's the companion's own TLS.
enum RelayPump {
    /// The largest frame askeden.com's relay carries.
    static let maxFrame = 64 * 1024

    /// Returns whether the far end (the Mac) ever sent anything: a stream that ends without a
    /// byte from it never reached the Mac.
    @discardableResult
    static func run(local: any RelaySocket, upstream: any RelaySocket) async -> Bool {
        await pump(local: local, upstream: upstream).heard
    }

    /// How a stream ended: whether the Mac ever sent a byte, and whether this side (URLSession,
    /// WebKit) closed it first, before any answer: that says nothing about the Mac or the relay.
    struct End: Equatable, Sendable {
        var heard: Bool
        var closedHere: Bool
    }

    /// `run`, telling `heard` the moment the Mac's first byte arrives (a stream that lives for
    /// minutes, the window's socket, counts from then, not from its end).
    static func pump(local: any RelaySocket, upstream: any RelaySocket, heard onHeard: @escaping @Sendable () -> Void = {}) async -> End {
        let heard = Flag()
        let closedHere = await withTaskGroup(of: Bool.self) { group -> Bool in
            // Each says whether it was the local end closing (not the relay failing a send).
            group.addTask { await copy(from: local, to: upstream, heard: nil, onHeard: nil) }
            group.addTask {
                _ = await copy(from: upstream, to: local, heard: heard, onHeard: onHeard)
                return false
            }
            let first = await group.next() ?? false  // one side is done: so is the stream
            local.close()
            upstream.close()
            return first
        }
        return End(heard: heard.isSet, closedHere: closedHere && !heard.isSet)
    }

    /// Copies until either end stops; true when it was the source that ended (rather than the
    /// sink refusing a send).
    private static func copy(from source: any RelaySocket, to sink: any RelaySocket, heard: Flag?,
                             onHeard: (@Sendable () -> Void)?) async -> Bool {
        while !Task.isCancelled {
            guard let data = try? await source.receive() else { return true }
            guard !data.isEmpty else { continue }
            if let heard, !heard.isSet {
                heard.set()
                onHeard?()
            }
            var offset = 0
            while offset < data.count {  // never a frame over 64 KiB
                let end = min(offset + maxFrame, data.count)
                do {
                    try await sink.send(data.subdata(in: offset..<end))
                } catch {
                    return false
                }
                offset = end
            }
        }
        return true
    }

    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }
}

/// The iPhone's end of the encrypted relay: a listener on 127.0.0.1 (a random port, the same
/// one again when iOS takes it away) that
/// turns each connection URLSession makes into one relay stream to the Mac, a WebSocket to
/// `wss://askeden.com/api/relay/connect?to=<the Mac's device id>`. So JarvisAPI simply talks
/// to `https://127.0.0.1:<port>` with the Mac's pinned fingerprint, and TLS runs end to end:
/// askeden.com carries ciphertext it can't read.
final class RelayTunnel: @unchecked Sendable {
    static let connectURL = URL(string: "wss://askeden.com/api/relay/connect")!

    let macDeviceID: String
    private let makeUpstream: @Sendable () -> (any RelaySocket)?
    private let queue = DispatchQueue(label: "com.askeden.jarvis.relay")
    private let lock = NSLock()
    private var listener: NWListener?
    private var readyPort: UInt16?
    /// The port it listened on last: asked for first when it listens again, so a page loaded
    /// from it (the iPad's Mac window, whose address is this port) keeps working.
    private var lastPort: UInt16?
    /// The listener being made, shared by every request that asks meanwhile.
    private var starting: Task<UInt16, Error>?
    /// How many times it was stopped (a listener made before the last stop is closed at once).
    private var stops = 0
    private var lastRefused: Date?
    private var lastHeard: Date?

    /// upstream: a new relay stream (nil when signed out).
    init(macDeviceID: String, makeUpstream: @escaping @Sendable () -> (any RelaySocket)?) {
        self.macDeviceID = macDeviceID
        self.makeUpstream = makeUpstream
    }

    /// The live tunnel to this Mac, on this account's token.
    static func live(macDeviceID: String, session: URLSession = .shared) -> RelayTunnel {
        RelayTunnel(macDeviceID: macDeviceID) {
            guard let token = AccountKeychain.token,
                  var components = URLComponents(url: connectURL, resolvingAgainstBaseURL: false) else { return nil }
            components.queryItems = [URLQueryItem(name: "to", value: macDeviceID)]
            guard let url = components.url else { return nil }
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            return WebSocketRelaySocket(request: request, session: session)
        }
    }

    /// The port it listens on, once it is.
    var port: UInt16? { lock.withLock { readyPort } }

    /// Starts listening (once; callers meanwhile wait for the same listener); the port. When
    /// iOS took the listener away, the next call listens again, on the same port when it's free.
    func start() async throws -> UInt16 {
        let (ready, making): (UInt16?, Task<UInt16, Error>?) = lock.withLock {
            if let readyPort { return (readyPort, nil) }
            if let starting { return (nil, starting) }
            let task = Task { try await self.listen() }
            starting = task
            return (nil, task)
        }
        if let ready { return ready }
        guard let making else { throw NWError.posix(.EADDRNOTAVAIL) }
        return try await making.value
    }

    private func listen() async throws -> UInt16 {
        let (previous, stops) = lock.withLock { (lastPort, self.stops) }
        do {
            var made: (NWListener, UInt16)?
            if let previous { made = try? await open(on: previous) }
            if made == nil { made = try await open(on: nil) }
            guard let (listener, port) = made else { throw NWError.posix(.EADDRNOTAVAIL) }
            let kept = lock.withLock { () -> Bool in
                guard stops == self.stops else { return false }  // stopped meanwhile
                starting = nil
                self.listener = listener
                readyPort = port
                lastPort = port
                return true
            }
            guard kept else {
                listener.cancel()
                throw CancellationError()
            }
            return port
        } catch {
            lock.withLock { if stops == self.stops { starting = nil } }
            throw error
        }
    }

    /// A listener on loopback: on `port`, or on any free port (nil).
    private func open(on port: UInt16?) async throws -> (NWListener, UInt16) {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback  // nothing off this iPhone can connect
        let listener: NWListener
        if let port {
            guard let wanted = NWEndpoint.Port(rawValue: port) else { throw NWError.posix(.EADDRNOTAVAIL) }
            listener = try NWListener(using: parameters, on: wanted)
        } else {
            listener = try NWListener(using: parameters)
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        let ready: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let resumed = RelayPump.Flag()
            let fail: @Sendable (Error) -> Void = { error in
                guard !resumed.isSet else { return }
                resumed.set()
                listener.cancel()
                continuation.resume(throwing: error)
            }
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard !resumed.isSet else { return }
                    resumed.set()
                    if let port = listener.port?.rawValue {
                        continuation.resume(returning: port)
                    } else {
                        continuation.resume(throwing: NWError.posix(.EADDRNOTAVAIL))
                    }
                case .failed(let error):
                    guard !resumed.isSet else {
                        // iOS took it away: the next request starts another. Cancelled, so its
                        // port is free again for that one (and these handlers let go of it).
                        self?.dropped(listener)
                        listener.cancel()
                        return
                    }
                    fail(error)
                case .waiting(let error) where port != nil:
                    fail(error)  // that port isn't to be had: any other will do
                case .cancelled:
                    self?.dropped(listener)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
        return (listener, ready)
    }

    private func dropped(_ listener: NWListener) {
        lock.withLock {
            guard self.listener === listener else { return }
            self.listener = nil
            readyPort = nil
        }
    }

    /// The listener goes as when iOS takes it away (tests).
    func dropListener() {
        lock.withLock { listener }?.cancel()
    }

    func stop() {
        let listener = lock.withLock {
            defer { self.listener = nil; readyPort = nil; starting = nil; stops += 1 }
            return self.listener
        }
        listener?.cancel()
    }

    /// A stream ended in the last few seconds without a byte from the Mac (it isn't on the
    /// relay, or askeden.com turned the stream down), and none has worked since.
    var refusedRecently: Bool {
        lock.withLock {
            guard let lastRefused, Date().timeIntervalSince(lastRefused) < 30 else { return false }
            return lastHeard.map { $0 < lastRefused } ?? true
        }
    }

    private func accept(_ connection: NWConnection) {
        let local = ConnectionRelaySocket(connection, queue: queue)
        Task {
            // The account's token is read here, off the queue every local connection's
            // callbacks run on.
            guard let upstream = self.makeUpstream() else {
                local.close()
                return
            }
            let end = await RelayPump.pump(local: local, upstream: upstream) {
                self.lock.withLock { self.lastHeard = Date() }
            }
            // A stream that heard the Mac worked (even after it said nothing for a while); one
            // closed from this side before any answer (a request given up, a socket WebKit
            // opened and never used) says nothing; any other never reached the Mac.
            if end.heard {
                self.lock.withLock { self.lastHeard = Date() }
            } else if !end.closedHere {
                self.lock.withLock { self.lastRefused = Date() }
            }
        }
    }
}

/// A loopback connection from URLSession.
final class ConnectionRelaySocket: RelaySocket, @unchecked Sendable {
    private let connection: NWConnection

    init(_ connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        connection.start(queue: queue)
    }

    func receive() async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: RelayPump.maxFrame) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: error)
                } else if isComplete {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    func close() {
        connection.cancel()
    }
}

/// One relay stream: binary WebSocket frames are the raw bytes of one TCP connection.
final class WebSocketRelaySocket: RelaySocket, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(request: URLRequest, session: URLSession) {
        task = session.webSocketTask(with: request)
        task.maximumMessageSize = 1 << 20
        task.resume()
    }

    func receive() async throws -> Data? {
        switch try await task.receive() {
        case .data(let data): return data
        case .string(let text): return Data(text.utf8)
        @unknown default: return Data()
        }
    }

    func send(_ data: Data) async throws {
        try await task.send(.data(data))
    }

    func close() {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
