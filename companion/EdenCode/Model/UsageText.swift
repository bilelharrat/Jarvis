import Foundation

/// The Usage page's words (iPhone redesign 8 A, 2026-11-11: mockups 08-usage-connection-a-1
/// and a-3; every subscription's limits, 2026-11-12): each limit's name, how much is used, when
/// it starts over and how old its numbers are, the limits grouped by provider and account, each
/// session's model and working time, and what the home's Usage button says (today's cost, or
/// the limit once one passes 80 %). Pure, so the tests can hold every rule to the mockup.
enum UsageText {
    /// Past this share of a limit the button shows the limit, and its meter turns orange.
    static let warnAt: Double = 80
    /// Closer than this to a reset, the line counts down ("Resets in 1 h 39 min, at 11:20 AM");
    /// further, it names the day ("Resets Tue 1:14 PM").
    static let countdown: TimeInterval = 12 * 3600
    /// The provider of a Mac from before 2026-11-12, which names none: its limits are Claude's.
    static let claude = "Claude"
    /// Older than this, a limit's numbers say when they're from ("As of 2 h ago").
    static let staleAfter: TimeInterval = 15 * 60
    /// Claude Code says "allowed" with no figure while a limit is under this share.
    static let quietUnder = 75

    static func isClaude(_ provider: String) -> Bool {
        provider.trimmed.caseInsensitiveCompare(claude) == .orderedSame
    }

    /// A limit as the page names it: Claude Code's kinds by name, another provider's by its
    /// length (Codex's five hours and week), else as the Mac labels it.
    static func name(_ window: PhoneUsage.Window) -> String {
        if let known = known(window.kind) { return known }
        if let minutes = window.minutes, let named = length(minutes) { return named }
        if !window.macLabel.isEmpty { return upperFirst(window.macLabel) }
        return name(window.kind)
    }

    /// A kind as the page names it (one it doesn't know: its words, capitalised).
    static func name(_ kind: String) -> String {
        known(kind) ?? (kind.isEmpty ? "Limit" : kind.replacingOccurrences(of: "_", with: " ").capitalized)
    }

    private static func known(_ kind: String) -> String? {
        switch kind {
        case "five_hour": "5-hour limit"
        case "seven_day", "weekly": "Weekly limit"
        case "seven_day_opus": "Weekly Opus limit"
        case "seven_day_sonnet": "Weekly Sonnet limit"
        case "overage": "Extra usage"
        default: nil
        }
    }

    /// A window's length as its limit's name: "5-hour limit", "Weekly limit", "Daily limit",
    /// "30-day limit", "90-minute limit".
    static func length(_ minutes: Int) -> String? {
        guard minutes > 0 else { return nil }
        if minutes == 7 * 1440 { return "Weekly limit" }
        if minutes == 1440 { return "Daily limit" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)-day limit" }
        if minutes % 60 == 0 { return "\(minutes / 60)-hour limit" }
        return "\(minutes)-minute limit"
    }

    /// The share of a limit used, 0…100, as its meter fills: nil with no figure (no meter),
    /// full once used up.
    static func fill(_ window: PhoneUsage.Window) -> Double? {
        if window.reset { return 0 }
        if window.status == "rejected" { return 100 }
        if let percent = window.percent { return min(100, max(0, percent)) }
        return nil
    }

    /// Beside a limit's name: "38% used"; with no figure, "Under 75%" while allowed and "Near
    /// the limit" once warned; "Used up" once refused, whatever the figure.
    static func used(_ window: PhoneUsage.Window) -> String? {
        if window.reset { return "0% used" }
        if window.status == "rejected" { return "Used up" }
        if let percent = window.percent { return "\(whole(percent))% used" }
        switch window.status {
        case "allowed_warning": return "Near the limit"
        case "allowed": return "Under \(quietUnder)%"
        default: return nil
        }
    }

    /// Those words say the warning themselves (no figure, or used up): the page writes them in
    /// the warning's ink.
    static func usedWarns(_ window: PhoneUsage.Window) -> Bool {
        !window.reset && (window.status == "rejected" || (window.percent == nil && window.status == "allowed_warning"))
    }

    /// The iPad's Settings and Queue: "38%", or the words when there's no figure ("Under 75%").
    static func short(_ window: PhoneUsage.Window) -> String {
        if window.reset { return "0%" }
        if window.status != "rejected", let percent = window.percent { return "\(whole(percent))%" }
        return used(window) ?? "—"
    }

    /// The meter turns orange, and the home's button shows the limit: from warnAt, once the
    /// provider warns, once used up. Never once it has started over.
    static func warns(_ window: PhoneUsage.Window) -> Bool {
        if window.reset { return false }
        return window.status == "rejected" || window.status == "allowed_warning" || (fill(window) ?? 0) >= warnAt
    }

    /// When a limit starts over: "Resets in 1 h 39 min, at 11:20 AM", "Resets today at
    /// 11:00 PM", "Resets tomorrow at 6:00 AM", "Resets Tue 1:14 PM", "Resets Nov 20, 6:00 AM";
    /// "Reset at 11:20 AM" once it has; nil when the provider hasn't said. Spoken (VoiceOver):
    /// the day and month in full ("Resets Tuesday 1:14 PM").
    static func resets(_ window: PhoneUsage.Window, now: Date = Date(), calendar: Calendar = .current,
                       spoken: Bool = false) -> String? {
        guard let at = window.resetsAt else { return nil }
        let left = at.timeIntervalSince(now)
        let time = clock(at, calendar: calendar)
        if window.reset || left <= 0 { return "Reset at \(time)" }
        if left < countdown { return "Resets in \(duration(left)), at \(time)" }
        if calendar.isDate(at, inSameDayAs: now) { return "Resets today at \(time)" }
        if isDay(at, daysAfter: 1, now, calendar) { return "Resets tomorrow at \(time)" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: at)).day ?? 0
        if days < 7 { return "Resets \(weekday(at, calendar: calendar, full: spoken)) \(time)" }
        return "Resets \(monthDay(at, calendar: calendar, full: spoken)), \(time)"
    }

    /// "As of 2 h ago" once a limit's numbers are older than staleAfter (when the Mac says they
    /// were true, else when it heard them); nil while fresh, unknown, or started over since.
    static func asOf(_ window: PhoneUsage.Window, now: Date = Date(), spoken: Bool = false) -> String? {
        guard !window.reset, let at = window.asOf ?? window.heard else { return nil }
        let age = now.timeIntervalSince(at)
        guard age > staleAfter else { return nil }
        return "As of \(ago(age, spoken: spoken)) ago"
    }

    /// How long ago, roughly: "16 min", "2 h" (from 1 h 30 min), "1 day", "3 days"; spoken,
    /// "16 minutes", "2 hours".
    static func ago(_ seconds: TimeInterval, spoken: Bool = false) -> String {
        let minutes = max(1, Int(seconds / 60))
        if minutes < 60 { return spoken ? "\(minutes) minute\(minutes == 1 ? "" : "s")" : "\(minutes) min" }
        let hours = max(1, Int((seconds / 3600).rounded()))
        if hours < 24 { return spoken ? "\(hours) hour\(hours == 1 ? "" : "s")" : "\(hours) h" }
        let days = max(1, Int((seconds / 86400).rounded()))
        return days == 1 ? "1 day" : "\(days) days"
    }

    // MARK: - Every subscription's limits

    /// The page's limits as it shows them: by provider, Claude's first and the others in the
    /// Mac's order; under each, by account in the Mac's order (the page names them when a
    /// provider has more than one); each account's limits in the Mac's order.
    static func groups(_ windows: [PhoneUsage.Window]) -> [UsageGroup] {
        var groups: [UsageGroup] = []
        for window in windows {
            let account = window.account.lowercased()
            let named = window.account.isEmpty ? ownAccount(window.provider) : window.account
            if let p = groups.firstIndex(where: { $0.id == window.provider.lowercased() }) {
                if let a = groups[p].accounts.firstIndex(where: { $0.id == account }) {
                    groups[p].accounts[a].windows.append(window)
                } else {
                    groups[p].accounts.append(UsageGroup.Account(id: account, name: named, windows: [window]))
                }
            } else {
                groups.append(UsageGroup(provider: window.provider,
                                         accounts: [UsageGroup.Account(id: account, name: named, windows: [window])]))
            }
        }
        return groups.filter { isClaude($0.provider) } + groups.filter { !isClaude($0.provider) }
    }

    /// An account the Mac doesn't name, among others: Claude Code's own (its default
    /// ~/.claude, as the Mac's Settings calls it), or the provider's.
    static func ownAccount(_ provider: String) -> String {
        "\(isClaude(provider) ? "Claude Code" : provider)’s own account"
    }

    /// A limit named on a line of its own, away from the page's headings (the home's button,
    /// the iPad's Settings): "5-hour limit" while the Mac sends one subscription's; with its
    /// provider among several ("Codex weekly limit"); and its account when its provider has
    /// more than one.
    /// In a sentence ("86% of the weekly limit used") the limit's own name starts in lower case.
    static func fullName(_ window: PhoneUsage.Window, among windows: [PhoneUsage.Window],
                         inSentence: Bool = false) -> (name: String, account: String?) {
        let groups = groups(windows)
        let limit = name(window)
        let named = groups.count > 1 ? "\(window.provider) \(lowerFirst(limit))" : inSentence ? lowerFirst(limit) : limit
        guard let group = groups.first(where: { $0.id == window.provider.lowercased() }), group.byAccount else { return (named, nil) }
        return (named, group.accounts.first { $0.id == window.account.lowercased() }?.name)
    }

    /// The iPad's Settings row: "Claude 5-hour limit (you@example.com)".
    static func fullLabel(_ window: PhoneUsage.Window, among windows: [PhoneUsage.Window]) -> String {
        let (name, account) = fullName(window, among: windows)
        return account.map { "\(name) (\($0))" } ?? name
    }

    private static func whole(_ percent: Double) -> Int { Int(min(100, max(0, percent)).rounded()) }

    /// "Weekly limit" → "weekly limit" (in a sentence, after a provider); "5-hour limit" and
    /// "GPU limit" stay.
    static func lowerFirst(_ words: String) -> String {
        guard let first = words.first, first.isUppercase else { return words }
        let second = words.dropFirst().first
        if let second, second.isUppercase { return words }
        return first.lowercased() + words.dropFirst()
    }

    private static func upperFirst(_ words: String) -> String {
        guard let first = words.first else { return words }
        return first.uppercased() + words.dropFirst()
    }

    /// "1 h 39 min", "24 min", "2 h": a whole minute at least, rounded up (a reset 30 s away
    /// is "1 min" away, never "0 min").
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// A session's working time today: "38 min so far" while it works, "10 min", "1 h 5 min".
    static func worked(_ seconds: Double, working: Bool) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        if minutes < 1 { return working ? "just started" : "under a minute" }
        let hours = minutes / 60, rest = minutes % 60
        let said = hours == 0 ? "\(minutes) min" : rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
        return working ? "\(said) so far" : said
    }

    /// A session's line under its title: its model and working time ("Opus 5.5 · 38 min so
    /// far"); the page adds "waiting for you" in orange after it when it waits on the owner.
    /// seconds: as now (a working one's, counted on from when the answer came).
    static func sessionLine(_ session: PhoneUsage.SessionCost, seconds: Double? = nil) -> String {
        let time = worked(seconds ?? session.seconds, working: session.working)
        return session.model.isEmpty ? time : "\(session.model) · \(time)"
    }

    /// A working session's seconds now: what the Mac said, and the time since it said it.
    static func secondsNow(_ session: PhoneUsage.SessionCost, fetched: Date, now: Date = Date()) -> Double {
        session.working ? session.seconds + max(0, now.timeIntervalSince(fetched)) : session.seconds
    }

    /// The widest a bar can be is the costliest model's: each bar is its share of that one.
    static func bar(_ cost: Double, of models: [PhoneUsage.ModelCost]) -> Double {
        let top = models.map(\.cost).max() ?? 0
        return top > 0 ? min(1, max(0, cost / top)) : 0
    }

    /// The limit closest to running out, of every subscription's, once one warns (warns): used
    /// up first, then the highest figure (a warning with no figure counts as 75 %).
    static func pressing(_ usage: PhoneUsage?) -> PhoneUsage.Window? {
        guard let usage else { return nil }
        func closeness(_ window: PhoneUsage.Window) -> Double {
            window.status == "rejected" ? 101 : window.percent.map { min(100, max(0, $0)) } ?? Double(quietUnder)
        }
        return usage.windows.filter(warns).max { closeness($0) < closeness($1) }
    }

    /// The home's Usage button: today's cost ("$4.51"), or the limit once one warns ("86% used",
    /// "Near limit", "Used up", orange); and what VoiceOver says for it, naming the provider
    /// and account when the Mac sends more than one ("Usage: 86% of the Claude 5-hour limit
    /// used (you@example.com)").
    static func button(_ usage: PhoneUsage?) -> (text: String, warn: Bool, label: String) {
        guard let usage else { return ("Usage", false, "Usage") }
        if let window = pressing(usage) {
            let (limit, account) = fullName(window, among: usage.windows, inSentence: true)
            let whose = account.map { " (\($0))" } ?? ""
            if window.status == "rejected" { return ("Used up", true, "Usage: the \(limit) is used up\(whose)") }
            if let percent = window.percent {
                return ("\(whole(percent))% used", true, "Usage: \(whole(percent))% of the \(limit) used\(whose)")
            }
            return ("Near limit", true, "Usage: near the \(limit)\(whose)")
        }
        let cost = Money.text(usage.today)
        return (cost, false, "Usage: \(cost) today")
    }

    /// "of your $20.00 daily cap", when there is a cap.
    static func cap(_ usage: PhoneUsage) -> String? {
        usage.dayCap > 0 ? "of your \(Money.text(usage.dayCap)) daily cap" : nil
    }

    /// Sessions today, with none to list: a Mac from before 2026-11-11 can't say each one's
    /// cost; a newer one ran none today, or has since let today's go from its list (it keeps
    /// the last ended ones only).
    static func noSessions(_ usage: PhoneUsage) -> String {
        guard usage.today > 0 else { return "No sessions have run today." }
        return usage.sessionsKnown ? "Today’s sessions are no longer listed on your Mac."
            : "Each session’s cost shows here once Eden Code on your Mac is updated."
    }

    // MARK: - Dates

    /// The calendar's own locale and zone (the iPhone's: Calendar.current), so a test can fix them.
    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(locale: calendar.locale ?? .autoupdatingCurrent, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// "11:20 AM" (or "11:20" where the iPhone keeps a 24-hour clock).
    static func clock(_ date: Date, calendar: Calendar) -> String {
        date.formatted(style(calendar).hour().minute())
    }

    /// "Tue" ("Tuesday" in full, for VoiceOver).
    static func weekday(_ date: Date, calendar: Calendar, full: Bool = false) -> String {
        date.formatted(style(calendar).weekday(full ? .wide : .abbreviated))
    }

    /// "Nov 20" ("November 20" in full).
    static func monthDay(_ date: Date, calendar: Calendar, full: Bool = false) -> String {
        date.formatted(style(calendar).month(full ? .wide : .abbreviated).day())
    }

    /// date falls on the day `days` after now's (1: tomorrow, -1: yesterday).
    private static func isDay(_ date: Date, daysAfter days: Int, _ now: Date, _ calendar: Calendar) -> Bool {
        guard let day = calendar.date(byAdding: .day, value: days, to: now) else { return false }
        return calendar.isDate(date, inSameDayAs: day)
    }
}

/// One provider's limits on the Usage page (UsageText.groups): "Claude", with each of its
/// accounts' limits.
struct UsageGroup: Equatable, Identifiable {
    struct Account: Equatable, Identifiable {
        /// The account as the Mac names it, in lower case ("" when it doesn't).
        var id: String
        /// As the page shows it: the Mac's words ("you@example.com"), or "Claude Code’s own
        /// account" when it names none.
        var name: String
        var windows: [PhoneUsage.Window]
    }

    /// As the Mac names it: "Claude", "Codex".
    var provider: String
    var accounts: [Account]
    var id: String { provider.lowercased() }
    /// More than one account: the page names each one over its limits.
    var byAccount: Bool { accounts.count > 1 }
}
