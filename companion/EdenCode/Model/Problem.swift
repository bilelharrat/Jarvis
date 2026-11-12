import Foundation
import Network

/// What went wrong talking to the Mac, in Eden Code's words, and the one thing to do about it:
/// offline (this iPhone has no network), the Mac can't be reached (asleep, Eden Code closed,
/// another network), the Mac forgot this iPhone (unpaired or its pairing expired), the phone
/// page switched off on the Mac, or anything else. The store's banner shows it with its button.
///
/// The companion's JarvisError words say "Eden Secretary" (they're shared with the Eden app,
/// which this app must not change), so the cases this app meets are worded here.
struct EdenCodeProblem: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case offline, unreachable, unpaired, switchedOff, notYourMac, other }
    enum Action: Equatable, Sendable { case retry, pairAgain }

    var kind: Kind
    var title: String
    var message: String
    var action: Action

    /// One line, for the places that show only text (and VoiceOver).
    var text: String { "\(title). \(message)" }
    var actionLabel: String { action == .pairAgain ? "Pair again" : "Try again" }

    /// nil for what isn't a problem (a task cancelled as the screen changed).
    init?(_ error: Error, online: Bool) {
        if error is CancellationError { return nil }
        if let url = error as? URLError, url.code == .cancelled { return nil }
        if !online || (error as? URLError)?.code == .notConnectedToInternet || (error as? URLError)?.code == .dataNotAllowed {
            self.init(.offline, "You’re offline", "Connect to Wi‑Fi or mobile data. Eden Code tries again by itself.", .retry)
            return
        }
        switch error as? JarvisError {
        case .unreachable, .timedOut, .connectionLost:
            self.init(.unreachable, "Can’t reach your Mac",
                      "It may be asleep, or Eden Code isn’t open on it. Wake your Mac and keep Eden Code running. Away from home, sign in to your Eden account in the Eden app, or use Tailscale.", .retry)
        case .unpaired, .notPinned:
            self.init(.unpaired, "Your Mac doesn’t know this iPhone anymore",
                      "It was removed on the Mac or its pairing expired. On your Mac, open Eden Code › On your phone and pair again.", .pairAgain)
        case .certificateMismatch, .fingerprintRefused:
            self.init(.notYourMac, "This isn’t your Mac",
                      "Something else answered at your Mac’s address, so nothing was sent. Check you’re on your own network, then try again.", .retry)
        case .rejected(let message) where message.contains("Open on my phone") || message.contains("Hand off to phone"):
            self.init(.switchedOff, "Turned off on your Mac",
                      "Turn on Eden Code on your phone on the Mac: Eden Code › More › Open on my phone.", .retry)
        case .server(let status, _) where Self.relayDown(status):
            // (Eden's relay, or what's in front of it, answering for a Mac it can't reach.)
            self.init(.unreachable, "Can’t reach your Mac",
                      "Eden’s relay isn’t getting through to your Mac right now. Eden Code tries again by itself.", .retry)
        case .server(_, let message):
            self.init(.other, "Your Mac had a problem",
                      Self.said(message) ?? "Try again in a moment. If it keeps happening, restart Eden Code on your Mac.", .retry)
        case .unavailable:
            self.init(.other, "Your Mac can’t do that right now", "Try again in a moment.", .retry)
        case .notJarvis:
            // An answer that isn't what the Mac sends: empty, cut off, or someone else's page
            // (a hotel's sign-in page, say).
            self.init(.other, Self.nonsense.title, Self.nonsense.message, .retry)
        case .some(let jarvis):
            self.init(.other, Self.ours(jarvis.title), Self.ours(jarvis.message), .retry)
        case .none where error is DecodingError:
            self.init(.other, Self.nonsense.title, Self.nonsense.message, .retry)
        case .none:
            self.init(.other, "Something went wrong", "Try again in a moment.", .retry)
        }
    }

    /// An answer that can't be read.
    private static let nonsense = (title: "Your Mac’s answer didn’t make sense",
                                   message: "Try again. If it keeps happening, update Eden Code on your Mac and on this iPhone.")

    init(_ kind: Kind, _ title: String, _ message: String, _ action: Action) {
        self.kind = kind
        self.title = title
        self.message = message
        self.action = action
    }

    /// The shared words, with this app's name.
    static func ours(_ text: String) -> String {
        text.replacingOccurrences(of: "Eden Secretary", with: "Eden Code")
    }

    /// The statuses a relay (or a proxy in front of it) answers with when what's behind it
    /// doesn't: bad gateway, gateway timeout, Cloudflare's 520 to 530.
    static func relayDown(_ status: Int) -> Bool {
        status == 502 || status == 504 || (520...530).contains(status)
    }

    /// The Mac's own words for a problem, when it gave some (not a web page, not "HTTP 500").
    private static func said(_ message: String?) -> String? {
        guard let message = message?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty,
              message.count < 300, !message.contains("<") else { return nil }
        return ours(message)
    }
}

/// Whether this iPhone has any network at all (to say "offline" rather than blame the Mac).
final class NetworkWatch: @unchecked Sendable {
    static let shared = NetworkWatch()
    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var satisfied = true

    var online: Bool { lock.withLock { self.satisfied } }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            lock.withLock { self.satisfied = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "edencode.network"))
    }
}

extension EdenCodeProblem {
    /// One line for an error, in this app's words (nil when it isn't a problem).
    static func describe(_ error: Error) -> String? {
        EdenCodeProblem(error, online: NetworkWatch.shared.online)?.text
    }
}
