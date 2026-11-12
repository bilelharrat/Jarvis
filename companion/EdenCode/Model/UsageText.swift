import Foundation

/// The Usage page's words (iPhone redesign 8 A, 2026-11-11: mockups 08-usage-connection-a-1
/// and a-3): when each of the plan's limits starts over, how long ago the plan was heard, each
/// session's model and working time, and what the home's Usage button says (today's cost, or
/// the limit once one passes 80 %). Pure, so the tests can hold every rule to the mockup.
enum UsageText {
    /// Past this share of a limit the button shows the limit, and its meter turns orange.
    static let warnAt: Double = 80
    /// Closer than this to a reset, the line counts down ("Resets in 1 h 39 min, at 11:20 AM");
    /// further, it names the day ("Resets Saturday at 6:00 AM").
    static let countdown: TimeInterval = 12 * 3600

    /// A limit as the page names it.
    static func name(_ kind: String) -> String {
        switch kind {
        case "five_hour": "5-hour limit"
        case "seven_day", "weekly": "Weekly limit"
        case "seven_day_opus": "Weekly Opus limit"
        case "seven_day_sonnet": "Weekly Sonnet limit"
        case "overage": "Extra usage"
        default: kind.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// The share of a limit used, 0…100, as its meter fills (nil: no figure, and not used up).
    static func fill(_ window: PhoneUsage.Window) -> Double? {
        if window.reset { return 0 }
        if let percent = window.percent { return min(100, max(0, percent)) }
        return window.status == "rejected" ? 100 : nil
    }

    /// "38% used", "Used up", or nothing when Claude Code gave no figure.
    static func used(_ window: PhoneUsage.Window) -> String? {
        if window.reset { return "0% used" }
        if let percent = window.percent { return "\(Int(min(100, max(0, percent)).rounded()))% used" }
        return window.status == "rejected" ? "Used up" : nil
    }

    /// The meter turns orange from warnAt (and a limit used up).
    static func warns(_ window: PhoneUsage.Window) -> Bool {
        (fill(window) ?? 0) >= warnAt
    }

    /// When a limit starts over: "Resets in 1 h 39 min, at 11:20 AM", "Resets tomorrow at
    /// 6:00 AM", "Resets Saturday at 6:00 AM", "Resets Nov 20 at 6:00 AM"; "Reset at 11:20 AM"
    /// once it has; nil when Claude Code hasn't said.
    static func resets(_ window: PhoneUsage.Window, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let at = window.resetsAt else { return nil }
        let left = at.timeIntervalSince(now)
        let time = clock(at, calendar: calendar)
        if window.reset || left <= 0 { return "Reset at \(time)" }
        if left < countdown { return "Resets in \(duration(left)), at \(time)" }
        if calendar.isDate(at, inSameDayAs: now) { return "Resets today at \(time)" }
        if isDay(at, daysAfter: 1, now, calendar) { return "Resets tomorrow at \(time)" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: at)).day ?? 0
        if days < 7 { return "Resets \(weekday(at, calendar: calendar)) at \(time)" }
        return "Resets \(monthDay(at, calendar: calendar)) at \(time)"
    }

    /// "1 h 39 min", "24 min", "2 h": a whole minute at least, rounded up (a reset 30 s away
    /// is "1 min" away, never "0 min").
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// "Updated just now", "Updated a minute ago", "Updated 12 minutes ago", "Updated an hour
    /// ago", "Updated 3 hours ago", "Updated yesterday", "Updated 4 days ago".
    static func updated(_ heard: Date?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let heard else { return nil }
        let ago = max(0, now.timeIntervalSince(heard))
        switch ago {
        case ..<50: return "Updated just now"
        case ..<110: return "Updated a minute ago"
        case ..<(55 * 60): return "Updated \(Int((ago / 60).rounded())) minutes ago"
        case ..<(100 * 60): return "Updated an hour ago"
        case ..<(20 * 3600): return "Updated \(Int((ago / 3600).rounded())) hours ago"
        default:
            if isDay(heard, daysAfter: -1, now, calendar) || ago < 36 * 3600 { return "Updated yesterday" }
            return "Updated \(Int((ago / 86400).rounded())) days ago"
        }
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

    /// The limit closest to running out, once it's past warnAt.
    static func pressing(_ usage: PhoneUsage?) -> PhoneUsage.Window? {
        guard let usage else { return nil }
        return usage.windows.filter(warns).max { (fill($0) ?? 0) < (fill($1) ?? 0) }
    }

    /// The home's Usage button: today's cost ("$4.51"), or the limit once one passes 80 %
    /// ("86% used", orange); and what VoiceOver says for it.
    static func button(_ usage: PhoneUsage?) -> (text: String, warn: Bool, label: String) {
        guard let usage else { return ("Usage", false, "Usage") }
        if let window = pressing(usage) {
            let limit = name(window.kind)
            guard let percent = window.percent, !window.reset else {
                return ("Used up", true, "Usage: the \(limit) is used up")
            }
            let whole = Int(min(100, max(0, percent)).rounded())
            return ("\(whole)% used", true, "Usage: \(whole)% of the \(limit) used")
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

    static func weekday(_ date: Date, calendar: Calendar) -> String {
        date.formatted(style(calendar).weekday(.wide))
    }

    static func monthDay(_ date: Date, calendar: Calendar) -> String {
        date.formatted(style(calendar).month(.abbreviated).day())
    }

    /// date falls on the day `days` after now's (1: tomorrow, -1: yesterday).
    private static func isDay(_ date: Date, daysAfter days: Int, _ now: Date, _ calendar: Calendar) -> Bool {
        guard let day = calendar.date(byAdding: .day, value: days, to: now) else { return false }
        return calendar.isDate(date, inSameDayAs: day)
    }
}
