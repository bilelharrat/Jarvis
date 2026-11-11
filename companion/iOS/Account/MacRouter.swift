import Foundation
import Network

/// Chooses how the iPhone reaches its Mac (MacRoute): straight to its address while that
/// answers, else, when the owner is signed in to their Eden Secretary account and the Mac is linked
/// to it, through the encrypted relay. Whether the address answers is a quick TCP knock
/// (1.5 s at most).
///
/// A request never waits on a knock once one has answered: it goes the way the last knock
/// found, at once, and a knock that's getting old is asked again in the background (an answer
/// after 30 s; no answer after a minute, then less and less often, at most every 5 minutes).
/// One knock at a time per address, however many requests ask. Only the first request after
/// launch, a new pairing or a real change of network (another Wi-Fi, cellular, offline and
/// back) waits for that knock, and it starts as soon as the router knows the pairing. A
/// machine paired through the relay because none of its addresses answered (Eden Code on a
/// cloud server with no open port) is never knocked: the relay is its way.
actor MacRouter: MacRoute.Router {
    static let shared = MacRouter()

    enum Route: Equatable, Sendable {
        case direct
        case relay
    }

    /// The whole decision. directReachable: the knock answered. relayRefused: a relay stream
    /// to this Mac just ended without a word from it (it isn't on the relay). relayOnly: it was
    /// paired through the relay, as no address of it answered: never straight to its address.
    static func decide(directReachable: Bool, signedIn: Bool, macDeviceID: String?, relayRefused: Bool,
                       relayOnly: Bool = false) -> Route {
        guard signedIn, let macDeviceID, !macDeviceID.isEmpty else { return .direct }
        if relayOnly { return .relay }
        guard !directReachable, !relayRefused else { return .direct }
        return .relay
    }

    /// Which pairing the relay is for: the companion's one pairing (PairingStore), or, in the
    /// Eden Code app, the Mac chosen among its own (EdenCode/MacStore sets this at launch).
    nonisolated(unsafe) static var pairingSource: @Sendable () -> Pairing? = { PairingStore.load() }
    /// Whether a pairing was made through the relay because none of its addresses answered:
    /// Eden Code's MacStore remembers which; the companion's pairings never are.
    nonisolated(unsafe) static var relayOnlySource: @Sendable (Pairing) -> Bool = { _ in false }

    static let probeTimeout: TimeInterval = 1.5
    /// How long an answer stands before it's asked again (in the background).
    static let probeLife: TimeInterval = 30
    /// No answer: asked again (in the background) after a minute, then twice as long each
    /// time, at most every 5 minutes; and at once when the network really changes.
    static let retryFirst: TimeInterval = 60
    static let retryMost: TimeInterval = 300

    /// The pairing's address and the Mac's account device id, and whether this iPhone is
    /// signed in: read from the Keychain, again whenever either changes (reload()).
    private struct Config: Equatable {
        var direct: URL?
        var macDeviceID: String?
        var signedIn = false
        var relayOnly = false
    }

    /// What a knock found, when, and how many knocks in a row found nothing.
    struct Probe: Equatable, Sendable {
        var at: Date
        var reachable: Bool
        var misses = 0

        /// Time to knock again (in the background: the answer stands meanwhile).
        func stale(at now: Date) -> Bool {
            let life = reachable ? MacRouter.probeLife
                : min(MacRouter.retryMost, MacRouter.retryFirst * pow(2, Double(max(0, misses - 1))))
            return now.timeIntervalSince(at) >= life
        }
    }

    /// The network as far as reaching the Mac goes: whether it's up, through which interfaces,
    /// to which gateways. NWPathMonitor also calls on changes that leave all three as they were;
    /// those keep what the knocks found.
    struct NetworkPath: Equatable, Sendable {
        var status: String
        var interfaces: [String]
        var gateways: [String]

        init(status: String, interfaces: [String], gateways: [String]) {
            self.status = status
            self.interfaces = interfaces.sorted()
            self.gateways = gateways.sorted()
        }

        init(_ path: NWPath) {
            self.init(status: "\(path.status)",
                      interfaces: path.availableInterfaces.map { "\($0.type):\($0.name)" },
                      gateways: path.gateways.map { "\($0)" })
        }
    }

    private var config: Config?
    private var probes: [String: Probe] = [:]
    /// The knock under way per address (host:port), shared by every request that waits on it.
    private var knocks: [String: Task<Bool, Never>] = [:]
    /// The network last seen, and how many times it really changed (a knock from before the
    /// last change says nothing about this one).
    private var network: NetworkPath?
    private var networkChanges = 0
    private var tunnel: RelayTunnel?
    private var monitor: NWPathMonitor?
    /// The way the last request went, for the screen.
    private(set) var lastRoute: Route = .direct
    /// Knocks, for tests (host:port → reachable).
    private let knock: @Sendable (String, UInt16) async -> Bool
    /// The clock, for tests.
    private let now: @Sendable () -> Date
    /// False in tests that tell it the network themselves.
    private let watchesNetwork: Bool

    init(knock: (@Sendable (String, UInt16) async -> Bool)? = nil, now: @escaping @Sendable () -> Date = { Date() },
         watchesNetwork: Bool = true) {
        self.knock = knock ?? { host, port in await MacRouter.probe(host: host, port: port, timeout: MacRouter.probeTimeout) }
        self.now = now
        self.watchesNetwork = watchesNetwork
    }

    /// Reads the pairing and the account again (after pairing, unpairing, signing in or out,
    /// or learning the Mac's device id).
    func reload() {
        let pairing = Self.pairingSource()
        configure(direct: pairing?.baseURL, macDeviceID: pairing?.macDeviceID, signedIn: AccountKeychain.load() != nil,
                  relayOnly: pairing.map(Self.relayOnlySource) ?? false)
    }

    func configure(direct: URL?, macDeviceID: String?, signedIn: Bool, relayOnly: Bool = false) {
        let next = Config(direct: direct, macDeviceID: macDeviceID, signedIn: signedIn, relayOnly: relayOnly)
        guard next != config else { return }
        config = next
        if tunnel?.macDeviceID != macDeviceID || !signedIn {
            tunnel?.stop()
            tunnel = nil
        }
        watchNetwork()
        knockAhead()
    }

    /// Whether requests to the Mac go through the relay right now.
    var isRelaying: Bool { lastRoute == .relay }

    // MARK: - MacRoute.Router

    func base(for direct: URL) async -> URL {
        if config == nil { reload() }
        guard let config, config.signedIn, let mac = config.macDeviceID, Self.same(direct, config.direct) else {
            return direct
        }
        // A machine paired through the relay is never knocked.
        let reachable = config.relayOnly ? false : await isReachable(direct)
        let route = Self.decide(directReachable: reachable, signedIn: config.signedIn, macDeviceID: mac,
                                relayRefused: tunnel?.refusedRecently ?? false, relayOnly: config.relayOnly)
        lastRoute = route
        guard route == .relay, let relay = await relayBase(mac: mac) else {
            lastRoute = .direct
            return direct
        }
        return relay
    }

    func directFailed(_ direct: URL) async -> URL? {
        if config == nil { reload() }
        guard let config, config.signedIn, let mac = config.macDeviceID, Self.same(direct, config.direct),
              tunnel?.refusedRecently != true else { return nil }
        record(Self.key(direct), reachable: false)
        lastRoute = .relay
        return await relayBase(mac: mac)
    }

    func relayFailed(_ base: URL) async -> Bool {
        // The stream's end is noted a moment after URLSession hears it.
        for _ in 0..<5 {
            if tunnel?.refusedRecently == true {
                lastRoute = .direct
                return true
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    // MARK: - Plumbing

    private func relayBase(mac: String) async -> URL? {
        if tunnel == nil { tunnel = RelayTunnel.live(macDeviceID: mac) }
        guard let tunnel, let port = try? await tunnel.start() else { return nil }
        return URL(string: "https://127.0.0.1:\(port)")
    }

    /// Whether the address answers, as far as is known: at once when a knock has said (one
    /// that's getting old is asked again in the background); else the knock under way, shared
    /// with every request waiting on it.
    private func isReachable(_ direct: URL) async -> Bool {
        let key = Self.key(direct)
        if let known = probes[key] {
            if known.stale(at: now()) { knocking(direct) }
            return known.reachable
        }
        guard let running = knocking(direct) else { return true }
        return await running.value
    }

    /// The knock on `direct` under way, else a new one (off this actor: requests that already
    /// know their way go on meanwhile). Nil for an address with no host or port to knock on.
    @discardableResult
    private func knocking(_ direct: URL) -> Task<Bool, Never>? {
        let key = Self.key(direct)
        if let running = knocks[key] { return running }
        guard let host = direct.host, let port = UInt16(exactly: direct.port ?? MacAddress.defaultPort) else { return nil }
        let knock = self.knock
        let changes = networkChanges
        let task = Task.detached { [weak self] () -> Bool in
            let reachable = await knock(host, port)
            await self?.knocked(key, reachable: reachable, changes: changes)
            return reachable
        }
        knocks[key] = task
        return task
    }

    private func knocked(_ key: String, reachable: Bool, changes: Int) {
        // A knock from before the network changed: a new one is on its way for this one.
        guard changes == networkChanges else { return }
        knocks[key] = nil
        record(key, reachable: reachable)
    }

    private func record(_ key: String, reachable: Bool) {
        let misses = reachable ? 0 : (probes[key].map { $0.reachable ? 1 : $0.misses + 1 } ?? 1)
        probes[key] = Probe(at: now(), reachable: reachable, misses: misses)
    }

    /// Knocks now, in the background, when this pairing's next request will want to know.
    private func knockAhead() {
        guard let config, config.signedIn, let mac = config.macDeviceID, !mac.isEmpty, !config.relayOnly,
              let direct = config.direct, probes[Self.key(direct)] == nil else { return }
        knocking(direct)
    }

    /// What's known for an address, for tests.
    func known(_ direct: URL) -> Probe? { probes[Self.key(direct)] }

    private func watchNetwork() {
        guard watchesNetwork, monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let seen = NetworkPath(path)
            Task { await self?.networkChanged(to: seen) }
        }
        monitor.start(queue: DispatchQueue(label: "com.askeden.jarvis.route"))
        self.monitor = monitor
    }

    /// The network as NWPathMonitor sees it now. Only a real change (another Wi-Fi, cellular,
    /// offline and back) forgets what the knocks found, and knocks again at once.
    func networkChanged(to path: NetworkPath) {
        defer { network = path }
        guard let network, network != path else { return }
        probes = [:]
        knocks = [:]
        networkChanges += 1
        knockAhead()
    }

    static func key(_ url: URL) -> String { "\(url.host ?? ""):\(url.port ?? MacAddress.defaultPort)" }

    static func same(_ a: URL, _ b: URL?) -> Bool {
        guard let b else { return false }
        return a.scheme == b.scheme && key(a) == key(b)
    }

    /// A TCP knock on the Mac's address: true when it connects within the timeout.
    static func probe(host: String, port: UInt16, timeout: TimeInterval) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "com.askeden.jarvis.knock")
        return await withCheckedContinuation { continuation in
            let done = RelayPump.Flag()
            let finish: @Sendable (Bool) -> Void = { reachable in
                queue.async {
                    guard !done.isSet else { return }
                    done.set()
                    connection.cancel()
                    continuation.resume(returning: reachable)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting, .cancelled: finish(false)
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }
}
