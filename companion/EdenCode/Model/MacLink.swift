import Foundation
import UserNotifications

/// "Tell me when it's back": the notification when the Mac wakes (the wake card's bell).
enum WakeAlert {
    static func post(mac: String) {
        let content = UNMutableNotificationContent()
        content.title = "\(mac) is awake"
        content.body = "Eden Code carries on with your sessions."
        content.sound = .default
        content.threadIdentifier = "mac-awake"
        let request = UNNotificationRequest(identifier: "mac-awake-\(mac)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}

/// How the iPhone reaches its Mac now, for the home's foot line (iPhone redesign 8 A,
/// mockup 08-usage-connection-a-2): straight on the same network, through Eden's relay away
/// from home, or not at all because the Mac said it was going to sleep (MacSleepNotes). The
/// other ways it can't reach the Mac keep their own words (Problem.swift's banner says what to do).
enum MacLink: Equatable, Sendable {
    case connecting
    case direct
    case relay
    case asleep
    case unreachable
    case offline
    case switchedOff

    /// The line at the foot of home: "Connected to MacBook Air", "Connected to MacBook Air
    /// through the relay", "Reconnecting… MacBook Air is asleep".
    func line(mac: String) -> String {
        switch self {
        case .connecting: "Connecting to \(mac)…"
        case .direct: "Connected to \(mac)"
        case .relay: "Connected to \(mac) through the relay"
        case .asleep: "Reconnecting… \(mac) is asleep"
        case .unreachable: "Can’t reach \(mac)"
        case .offline: "You’re offline"
        case .switchedOff: "Turned off on \(mac)"
        }
    }

    /// All is well (a green dot, the muted words); otherwise the line is orange.
    var calm: Bool { self == .direct || self == .relay || self == .connecting }

    /// Whether the connection's banner ("Can’t reach your Mac", Try again) heads the list of
    /// sessions: not on the iPhone while the Mac sleeps, where the wake card at the foot says
    /// it, with its own Try again. phone: the iPhone's layout (the iPad's sidebar keeps it).
    func bannerShows(phone: Bool) -> Bool { !(phone && self == .asleep) }

    /// What the store knows, as the line says it. relayed: the last request went through the
    /// relay (MacRouter). asleep: the Mac said it was going to sleep, and hasn't answered since.
    static func from(issue: EdenCodeProblem.Kind?, switchedOff: Bool, loaded: Bool, relayed: Bool, asleep: Bool) -> MacLink {
        if switchedOff { return .switchedOff }
        switch issue {
        case .offline: return .offline
        case .switchedOff: return .switchedOff
        case .unreachable: return asleep ? .asleep : .unreachable
        case .unpaired, .notYourMac, .other: return .unreachable
        case nil: break
        }
        if !loaded { return asleep ? .asleep : .connecting }
        return relayed ? .relay : .direct
    }
}

/// What a Mac said of its sleep, kept on this iPhone per Mac (by its certificate's fingerprint,
/// as its pushes name it): it went to sleep (and when), and whether the owner asked to be told
/// when it's back ("Tell me when it's back" on the wake card). A Mac that answers again is
/// awake, whatever it said.
enum MacSleepNotes {
    private static let asleepKey = "edencode.macAsleep"      // fingerprint -> when it said so
    private static let tellKey = "edencode.macTellWhenBack"  // fingerprints

    static func asleep(_ fingerprint: String?, defaults: UserDefaults = .standard) -> Bool {
        guard let id = clean(fingerprint) else { return false }
        return (defaults.dictionary(forKey: asleepKey) as? [String: Double])?[id] != nil
    }

    /// The Mac said it's going to sleep (true) or that it woke (false), or answered (false).
    static func set(_ fingerprint: String?, asleep: Bool, at: Date = Date(), defaults: UserDefaults = .standard) {
        guard let id = clean(fingerprint) else { return }
        var all = defaults.dictionary(forKey: asleepKey) as? [String: Double] ?? [:]
        let was = all[id] != nil
        if asleep { all[id] = at.timeIntervalSince1970 } else { all[id] = nil }
        if was != asleep || asleep { defaults.set(all, forKey: asleepKey) }
    }

    static func wantsTold(_ fingerprint: String?, defaults: UserDefaults = .standard) -> Bool {
        guard let id = clean(fingerprint) else { return false }
        return (defaults.stringArray(forKey: tellKey) ?? []).contains(id)
    }

    static func tell(_ fingerprint: String?, _ on: Bool, defaults: UserDefaults = .standard) {
        guard let id = clean(fingerprint) else { return }
        var all = Set(defaults.stringArray(forKey: tellKey) ?? [])
        if on { all.insert(id) } else { all.remove(id) }
        defaults.set(all.sorted(), forKey: tellKey)
    }

    /// A push from a Mac about its sleep: the Mac's fingerprint and whether it's going to
    /// sleep (true) or woke (false); nil for any other push. Its payload is Eden Code's
    /// (companion_sleep: {"eden_code": {"kind": "code_mac_sleep" | "code_mac_awake", "fp": "…"}};
    /// Eden Secretary's Mac would put it under "jarvis", read too).
    static func notice(_ userInfo: [AnyHashable: Any]) -> (fingerprint: String, asleep: Bool)? {
        guard let body = (userInfo["eden_code"] ?? userInfo["jarvis"]) as? [String: Any], let kind = body["kind"] as? String,
              let fingerprint = clean(body["fp"] as? String) else { return nil }
        switch kind {
        case "code_mac_sleep": return (fingerprint, true)
        case "code_mac_awake": return (fingerprint, false)
        default: return nil
        }
    }

    /// A notice heard with no store to give it to (iOS woke the app in the background for the
    /// push, with no screen): kept for when the app opens, and the wake told if it was asked for.
    static func heardAlone(_ notice: (fingerprint: String, asleep: Bool), macs: [Pairing], defaults: UserDefaults = .standard) {
        set(notice.fingerprint, asleep: notice.asleep, defaults: defaults)
        guard !notice.asleep, wantsTold(notice.fingerprint, defaults: defaults) else { return }
        tell(notice.fingerprint, false, defaults: defaults)
        let pin = CertificatePin.normalize(notice.fingerprint)
        WakeAlert.post(mac: macs.first { $0.fingerprint.flatMap(CertificatePin.normalize) == pin }?.macLabel ?? "Your Mac")
    }

    private static func clean(_ fingerprint: String?) -> String? {
        let id = (fingerprint ?? "").lowercased().filter { $0.isHexDigit }
        return id.isEmpty ? nil : id
    }
}
