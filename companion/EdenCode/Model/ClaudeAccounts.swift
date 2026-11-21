import Foundation

// A session's Claude account from the phone (owner, 2026-11-20: "Make it so I can switch
// accounts when in the Eden code app"). Three messages sent from the iPhone sat behind the
// weekly stop on one Claude account and looked lost: the phone showed neither them nor why.
// The Mac's session view now carries the messages that wait (PhoneView.queue), why they wait
// (PhoneHold) and the session's Claude account with every account's use (PhoneClaude); POST
// /api/code/phone/account picks the account, as the Mac's model menu does.

/// A session's Claude account (code_claude_plan.session_accounts): the one it's set to (nil:
/// Automatic), the one its next step runs on, and every account with its week's use, as the
/// Mac's model menu lists them. A session no Claude account runs (another model, an API key),
/// or an older Mac, sends none.
struct PhoneClaude: Equatable, Sendable, Decodable {
    struct Account: Identifiable, Equatable, Sendable, Decodable {
        /// "" for Claude Code's own account (its usual sign-in), else the Mac's id for it.
        var id: String
        /// As the owner knows it: its email once signed in, else its name in Settings.
        var name: String
        /// Its name in the Mac's Settings ("Claude account 3"); "" for none.
        var label = ""
        var isDefault = false
        var signedIn = true
        /// The Mac has looked whether it's signed in (an account not looked at yet can be picked:
        /// the Mac looks then).
        var checked = true
        /// The share of its week and of its five hours used, 0…1; nil while unknown.
        var weekUsed: Double?
        var weekResets: Date?
        var fiveUsed: Double?
        var fiveResets: Date?
        /// Past the weekly stop the owner set on the Mac: its sessions wait.
        var stopped = false
        /// At one of Claude's own limits.
        var held = false

        init(id: String, name: String, label: String = "", isDefault: Bool = false, signedIn: Bool = true, checked: Bool = true,
             weekUsed: Double? = nil, weekResets: Date? = nil, fiveUsed: Double? = nil, fiveResets: Date? = nil,
             stopped: Bool = false, held: Bool = false) {
            self.id = id
            self.name = name
            self.label = label
            self.isDefault = isDefault
            self.signedIn = signedIn
            self.checked = checked
            self.weekUsed = weekUsed
            self.weekResets = weekResets
            self.fiveUsed = fiveUsed
            self.fiveResets = fiveResets
            self.stopped = stopped
            self.held = held
        }

        private enum Key: String, CodingKey {
            case id, name, label, checked, stopped, held
            case isDefault = "default"
            case signedIn = "signed_in"
            case weekUsed = "week_used"
            case weekResets = "week_resets"
            case fiveUsed = "five_used"
            case fiveResets = "five_resets"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.text(.id) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "an account without an id"))
            }
            self.id = id
            label = c.text(.label)?.trimmed ?? ""
            isDefault = c.flag(.isDefault) ?? id.isEmpty
            let named = c.text(.name)?.trimmed ?? ""
            name = named.isEmpty ? (label.isEmpty ? (isDefault ? AccountText.ownAccount : "Another Claude account") : label) : named
            signedIn = c.flag(.signedIn) ?? true
            checked = c.flag(.checked) ?? true
            weekUsed = c.number(.weekUsed).map { min(1, max(0, $0)) }
            weekResets = c.date(.weekResets)
            fiveUsed = c.number(.fiveUsed).map { min(1, max(0, $0)) }
            fiveResets = c.date(.fiveResets)
            stopped = c.flag(.stopped) ?? false
            held = c.flag(.held) ?? false
        }
    }

    /// The account it's set to; nil: Automatic (the account the Mac's Settings names, or, while
    /// the Mac spreads sessions, the one with the most room).
    var pinned: String?
    /// The account its next step runs on.
    var account = ""
    var spread = false
    /// The weekly stop, 0…1 (0.85: sessions wait once an account has used 85 % of its week).
    var weekStop = 0.85
    var accounts: [Account] = []

    init(pinned: String? = nil, account: String = "", spread: Bool = false, weekStop: Double = 0.85, accounts: [Account] = []) {
        self.pinned = pinned
        self.account = account
        self.spread = spread
        self.weekStop = weekStop
        self.accounts = accounts
    }

    private enum Key: String, CodingKey {
        case pinned, account, spread, accounts
        case weekStop = "week_stop"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        pinned = c.text(.pinned)
        account = c.text(.account) ?? ""
        spread = c.flag(.spread) ?? false
        weekStop = c.number(.weekStop).map { min(1, max(0, $0)) } ?? 0.85
        accounts = c.list(Account.self, .accounts)
    }

    var automatic: Bool { pinned == nil }
    /// The account its next step runs on, when the Mac listed it.
    var current: Account? { accounts.first { $0.id == account } }
    func named(_ id: String?) -> Account? { id.flatMap { id in accounts.first { $0.id == id } } }
}

/// Why a session's messages wait (code_phone.hold_of), nil while nothing holds it: the Mac's
/// own line, and, when it's the weekly stop on its Claude account (kind "claude_account"),
/// that account and when it frees up; how many messages wait.
struct PhoneHold: Equatable, Sendable, Decodable {
    static let claudeAccount = "claude_account"

    var why: String
    var kind = ""
    var account: String?
    var until: Date?
    var waiting = 0

    init(why: String, kind: String = "", account: String? = nil, until: Date? = nil, waiting: Int = 0) {
        self.why = why
        self.kind = kind
        self.account = account
        self.until = until
        self.waiting = waiting
    }

    private enum Key: String, CodingKey { case why, kind, account, until, waiting }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        why = c.text(.why)?.trimmed ?? ""
        kind = c.text(.kind) ?? ""
        account = c.text(.account)
        until = c.date(.until)
        waiting = max(0, c.integer(.waiting) ?? 0)
    }

    /// Picking another Claude account may free it.
    var onAccount: Bool { kind == Self.claudeAccount }
}

/// POST /account's answer: whether the Mac took it, its words, and the session's account and
/// hold as they are now.
struct PhoneAccountReply: Equatable, Sendable, Decodable {
    var ok: Bool
    var said: String
    var claude: PhoneClaude?
    var hold: PhoneHold?

    init(ok: Bool, said: String = "", claude: PhoneClaude? = nil, hold: PhoneHold? = nil) {
        self.ok = ok
        self.said = said
        self.claude = claude
        self.hold = hold
    }

    private enum Key: String, CodingKey { case ok, said, claude, hold }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        ok = c.flag(.ok) ?? true
        said = c.text(.said) ?? ""
        claude = c.object(PhoneClaude.self, .claude)
        hold = c.object(PhoneHold.self, .hold)
    }
}

/// The words for Claude accounts on the phone: each account's row in the picker, the held
/// session's banner, a message that waits. Pure, so the tests hold every rule.
enum AccountText {
    static let ownAccount = "Claude Code’s own account"
    static let automatic = "Automatic"
    static let switchAccount = "Switch account"
    static let pastStop = "past your weekly stop"

    /// What the owner calls it: its name in the Mac's Settings ("Claude account 3"), else its
    /// email.
    static func short(_ account: PhoneClaude.Account) -> String {
        account.label.isEmpty ? account.name : account.label
    }

    /// "44%" of a share 0…1.
    static func percent(_ share: Double) -> String { "\(Int((min(1, max(0, share)) * 100).rounded()))%" }

    /// When a limit starts over, short: "6 PM" today, "tomorrow 6 PM", "Fri 6:30 PM" within the
    /// week, "Nov 27, 6 PM" after; spoken (VoiceOver), the day in full ("Friday 6:30 PM").
    static func when(_ date: Date, now: Date = Date(), calendar: Calendar = .current, spoken: Bool = false) -> String {
        let time = clock(date, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow \(time)"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days > 0 && days < 7 { return "\(UsageText.weekday(date, calendar: calendar, full: spoken)) \(time)" }
        return "\(UsageText.monthDay(date, calendar: calendar, full: spoken)), \(time)"
    }

    /// "6 PM", "6:30 PM" (the Mac's stop line says it so); "18:00" on a 24-hour iPhone.
    static func clock(_ date: Date, calendar: Calendar) -> String {
        let style = Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone)
        let minute = calendar.component(.minute, from: date)
        let twelve = (DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: calendar.locale ?? .autoupdatingCurrent) ?? "h").contains("a")
        return minute == 0 && twelve ? date.formatted(style.hour()) : date.formatted(style.hour().minute())
    }

    /// An account's row under its name: what it is, its week ("Week 44% used · resets Fri 9 AM"),
    /// and past the stop or at a limit; "Not signed in on your Mac" for one that isn't.
    static func note(_ account: PhoneClaude.Account, stop: Double, now: Date = Date(), calendar: Calendar = .current,
                     spoken: Bool = false) -> String {
        var parts: [String] = []
        if !account.label.isEmpty && account.label != account.name { parts.append(account.label) }
        if account.isDefault && account.label.isEmpty && account.name != ownAccount { parts.append("Claude Code’s usual sign-in") }
        if !account.signedIn {
            parts.append(account.checked ? "Not signed in on your Mac" : "Not checked yet")
            return parts.joined(separator: " · ")
        }
        if let used = account.weekUsed {
            parts.append("Week \(percent(used)) used")
            if account.stopped { parts.append("past your \(percent(stop)) stop") }
            if let at = account.weekResets, at > now { parts.append("resets \(when(at, now: now, calendar: calendar, spoken: spoken))") }
        } else if account.stopped {
            parts.append("Past your weekly stop")
        }
        if account.held && !account.stopped { parts.append("at its limit") }
        return parts.joined(separator: " · ")
    }

    /// Automatic's row: what it picks, and the account that is for now.
    static func automaticNote(_ claude: PhoneClaude) -> String {
        let how = claude.spread ? "The account with the most room left" : "The account your Mac’s Settings picks"
        guard claude.automatic, let now = claude.current else { return how }
        return "\(how) · now \(short(now))"
    }

    /// The model sheet's Claude account row: "Automatic · Claude account 3", or the account
    /// picked; stopped while the account it runs on is past the stop. `picking`: a pick still
    /// on its way to the Mac (nil inside: Automatic).
    static func value(_ claude: PhoneClaude, picking: String?? = nil) -> (words: String, stopped: Bool) {
        let chosen: String?
        if let picking { chosen = picking } else { chosen = claude.pinned }
        guard let chosen else {
            let now = claude.current
            return (now.map { "\(automatic) · \(short($0))" } ?? automatic, now?.stopped ?? false)
        }
        let account = claude.named(chosen)
        return (account.map(short) ?? (chosen.isEmpty ? ownAccount : "Another Claude account"), account?.stopped ?? false)
    }

    /// The account can be picked: signed in, or not looked at yet (the Mac looks then).
    static func pickable(_ account: PhoneClaude.Account) -> Bool { account.signedIn || !account.checked }

    /// The held session's banner: its first line, the rest, and whether it offers Switch account.
    static func banner(_ hold: PhoneHold, claude: PhoneClaude?, now: Date = Date(), calendar: Calendar = .current,
                       spoken: Bool = false) -> (title: String, detail: String, switchable: Bool) {
        let waiting = waitingWords(hold.waiting)
        guard hold.onAccount, let claude else {
            let detail = [hold.why, waiting.map { "\($0)." } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            return ("On hold", detail, false)
        }
        let account = claude.named(hold.account ?? claude.account)
        let name = account.map(short) ?? "This session’s Claude account"
        let title = "On hold: \(name) is \(pastStop)"
        var lines: [String] = []
        if let until = hold.until ?? account?.weekResets, until > now {
            lines.append("It frees up \(at(until, now: now, calendar: calendar, spoken: spoken)).")
        }
        if let waiting {
            lines.append("\(waiting) for it.")
        } else {
            lines.append("A message sent now waits for it.")
        }
        let others = claude.accounts.contains { $0.id != account?.id && pickable($0) && !$0.stopped }
        if others { lines.append("Switch account to go on now.") }
        return (title, lines.joined(separator: " "), true)
    }

    /// "at 6 PM", "tomorrow at 6 PM", "on Fri at 6 PM" (in a sentence).
    static func at(_ date: Date, now: Date = Date(), calendar: Calendar = .current, spoken: Bool = false) -> String {
        let time = clock(date, calendar: calendar)
        if calendar.isDate(date, inSameDayAs: now) { return "at \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return "tomorrow at \(time)"
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if days > 0 && days < 7 { return "on \(UsageText.weekday(date, calendar: calendar, full: spoken)) at \(time)" }
        return "on \(UsageText.monthDay(date, calendar: calendar, full: spoken)) at \(time)"
    }

    /// "1 message waits", "3 messages wait"; nil for none.
    static func waitingWords(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 message waits" : "\(count) messages wait"
    }

    /// Under a message that waits: "Waiting", "Waiting · on hold".
    static func waitingTag(held: Bool) -> String { held ? "Waiting · on hold" : "Waiting" }
}
