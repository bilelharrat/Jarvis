import SwiftUI

// The iPhone redesign's item 8 A (2026-11-11; mockups 08-usage-connection-a-1, a-2, a-3,
// sources/08-usage-connection/usage.css): the Usage page, the home's Usage button, the Mac's
// line at the foot of home and the card that takes New session's place while the Mac sleeps.
// The iPhone only: the iPad keeps Settings' and the Queue's own usage.

// MARK: - The Usage page

/// Usage (a page sheet like Inbox, Queue and Settings, with a small title so the day's number
/// leads): today's cost against the daily cap and what it went to by model, every
/// subscription's limits as meters with when each resets (Claude's, Codex's, …: build 15),
/// then each session's cost, model and working time.
struct UsageSheet: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let _ = BodyCount.tick("UsageSheet")
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let usage = store.usage {
                    UsageTodayCard(usage: UsageTodayCard.Figures(usage)).equatable()
                    Text("At API prices. Claude’s share is covered by your plan.")
                        .font(.eden(size: 13)).foregroundStyle(EdenTheme.muted)
                        .padding(EdgeInsets(top: 8, leading: 6, bottom: 0, trailing: 6))
                    UsageLimitsSection(groups: UsageText.groups(usage.windows)).equatable()
                    UsageSessionsSection(sessions: usage.sessions, fetched: usage.fetched, empty: UsageText.noSessions(usage)) { id in
                        store.open(session: id)
                    }
                    .equatable()
                } else {
                    Text(Self.waiting(issue: store.issue, problem: store.usageProblem))
                        .font(.eden(size: 15)).foregroundStyle(EdenTheme.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(EdgeInsets(top: 10, leading: 16, bottom: 28, trailing: 16))
        }
        .scrollIndicators(.hidden)
        .background(EdenBackground())
        .navigationTitle("Usage")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refreshUsage() }
        .task { await store.refreshUsage() }
    }

    /// What the page says before today's usage is in: asking, or why it isn't coming (the Mac
    /// can't be reached, or it didn't send it). Pulling down asks again.
    static func waiting(issue: EdenCodeProblem?, problem: String?) -> String {
        if issue != nil { return "Can’t reach your Mac to see today’s usage. Pull down to try again." }
        if let problem { return "Today’s usage didn’t come. \(problem) Pull down to try again." }
        return "Asking your Mac…"
    }
}

/// The hairline the mockup draws between parts of a card (0.5 pt, ink at 13 %).
private struct UsageRule: View {
    var body: some View {
        Rectangle().fill(EdenTheme.ink.opacity(0.13)).frame(height: 0.5).accessibilityHidden(true)
    }
}

/// The page's cards: the app's milky glass, 22 pt corners, the mockup's softer shadow.
private extension View {
    func usageCard() -> some View {
        gGlass(RoundedRectangle(cornerRadius: 22, style: .continuous), shadowRadius: 12, shadowY: 8, shadowOpacity: 0.14)
    }
}

/// Today: the one big number, its cap beside it, then what it went to, model by model.
struct UsageTodayCard: View, Equatable {
    struct Figures: Equatable {
        var today: Double
        var cap: String?
        var models: [PhoneUsage.ModelCost]

        init(_ usage: PhoneUsage) {
            today = usage.today
            cap = UsageText.cap(usage)
            models = usage.byModel
        }
    }

    var usage: Figures
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool { a.usage == b.usage }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Today").font(.eden(size: 13, weight: .semibold)).foregroundStyle(EdenTheme.muted)
                .accessibilityHidden(true)  // (The amount says it: "Today, $4.51".)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) { amount; capWords }
                VStack(alignment: .leading, spacing: 2) { amount; capWords }
            }
            .padding(.top, 1)
            if !usage.models.isEmpty {
                UsageRule().padding(.top, 12).padding(.bottom, 10)
                VStack(spacing: 6) {
                    ForEach(usage.models, id: \.name) { model in
                        bar(model)
                    }
                }
                // (One element for VoiceOver, model by model: each line alone was a 17 pt
                // element, under the 44 pt Apple's audit asks of one.)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(usage.models.map { "\($0.name), \(Money.text($0.cost))" }.joined(separator: ". "))
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .usageCard()
    }

    private var amount: some View {
        Text(Money.text(usage.today))
            .font(.eden(size: 40, weight: .bold)).tracking(-0.3).monospacedDigit()
            .foregroundStyle(EdenTheme.ink)
            .lineLimit(1).minimumScaleFactor(0.7)
            // (A label with a word: "$4.51" alone was "not human-readable" to Apple's audit.)
            .accessibilityLabel("Today, \(Money.text(usage.today))")
            .accessibilityIdentifier("usage.today")
    }

    @ViewBuilder private var capWords: some View {
        if let cap = usage.cap {
            Text(cap).font(.eden(size: 15)).foregroundStyle(EdenTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// One model: its name, its bar (its share of the costliest one's), what it cost.
    @ViewBuilder private func bar(_ model: PhoneUsage.ModelCost) -> some View {
        let share = UsageText.bar(model.cost, of: usage.models)
        let track = GeometryReader { geo in
            UnevenRoundedRectangle(topLeadingRadius: 1, bottomLeadingRadius: 1, bottomTrailingRadius: 3, topTrailingRadius: 3)
                .fill(EdenTheme.accentFill)
                .frame(width: max(3, geo.size.width * share), height: 6)
                .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: 6)
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.name).foregroundStyle(EdenTheme.ink)
                        Spacer(minLength: 8)
                        Text(Money.text(model.cost)).monospacedDigit().foregroundStyle(EdenTheme.ink)
                    }
                    track
                }
            } else {
                HStack(spacing: 10) {
                    Text(model.name).foregroundStyle(EdenTheme.ink).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: 96 * EdenType.scaled(1), alignment: .leading)
                    track
                    Text(Money.text(model.cost)).monospacedDigit().foregroundStyle(EdenTheme.ink)
                        .lineLimit(1).fixedSize()
                        .frame(minWidth: 48 * EdenType.scaled(1), alignment: .trailing)
                }
            }
        }
        .font(.eden(size: 14))
    }
}

/// Every subscription's limits (build 15): a heading per provider, Claude's first ("Claude",
/// "Codex"), over a card of its limits; a provider with more than one account has a card per
/// account, each named at its top. A Mac from before 2026-11-12 sends Claude's alone, unnamed.
struct UsageLimitsSection: View, Equatable {
    var groups: [UsageGroup]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if groups.isEmpty {
                heading(UsageText.claude)
                Text("Your plan’s limits show here once a session has run.")
                    .font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 2)
                    .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .usageCard()
            }
            ForEach(groups) { group in
                heading(group.provider)
                VStack(spacing: 10) {
                    ForEach(group.accounts) { account in
                        UsageAccountCard(account: account, named: group.byAccount)
                    }
                }
            }
        }
    }

    /// "Claude", as "Sessions today" is drawn: a heading on the wallpaper (it wraps).
    private func heading(_ provider: String) -> some View {
        Text(provider).font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(EdgeInsets(top: 18, leading: 6, bottom: 8, trailing: 6))
    }
}

/// One account's limits, in a card: its name at the top when its provider has more than one
/// ("you@example.com", a heading for VoiceOver; an address breaks where it must rather than
/// end in "…"), then each limit.
struct UsageAccountCard: View {
    var account: UsageGroup.Account
    var named: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if named {
                Text(account.name).font(.eden(size: 14, weight: .semibold)).foregroundStyle(EdenTheme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                UsageRule().padding(.top, 10).padding(.bottom, 10)
            }
            // (By place: a Mac can send a kind twice, and the rows hold no state.)
            ForEach(Array(account.windows.enumerated()), id: \.offset) { index, window in
                if index > 0 { UsageRule().padding(.vertical, 10) }
                UsageLimitRow(window: window)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .usageCard()
    }
}

/// One limit: "5-hour limit · 38% used" (or, with no figure, "Under 75%", "Near the limit",
/// "Used up"), its meter when there's a figure (orange from 80 % or a warning), "Resets in
/// 1 h 39 min, at 11:20 AM" and, once its numbers are older than 15 minutes, "As of 2 h ago".
struct UsageLimitRow: View {
    var window: PhoneUsage.Window
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if window.resetsAt != nil || window.asOf != nil || window.heard != nil {
            // (it counts down, and its numbers age: this row alone redraws, once a minute, and
            // VoiceOver hears them as they are now. A minute from now, not from the clock's
            // minute: .everyMinute dates its first draw at the minute that began, so a reset
            // 24 min away said 25.)
            TimelineView(.periodic(from: .now, by: 60)) { context in row(now: context.date) }
        } else {
            row(now: Date())
        }
    }

    private func row(now: Date) -> some View {
        let warn = UsageText.warns(window)
        let name = UsageText.name(window)
        let used = UsageText.used(window)
        // ("Near the limit" and "Used up" carry the warning in their words: its ink.)
        let alarm = UsageText.usedWarns(window)
        let fill = UsageText.fill(window)
        let note = [UsageText.resets(window, now: now), UsageText.asOf(window, now: now)].compactMap { $0 }
        let spoken = [UsageText.resets(window, now: now, spoken: true), UsageText.asOf(window, now: now, spoken: true)].compactMap { $0 }
        return VStack(alignment: .leading, spacing: 0) {
            // (at the largest text sizes how much is used goes under the limit's name)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            layout {
                Text(name).font(.eden(size: 15, weight: .medium))
                    .foregroundStyle(EdenTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                if let used {
                    Text(used).font(.eden(size: 15, weight: alarm ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(alarm ? EdenTheme.needsInk : EdenTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let fill {
                Capsule()
                    .fill(warn ? EdenTheme.orange.opacity(0.18) : EdenTheme.accentFill.opacity(scheme == .dark ? 0.24 : 0.15))
                    .frame(height: 6)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(warn ? EdenTheme.orange : EdenTheme.accentFill)
                                .frame(width: geo.size.width * fill / 100)
                        }
                    }
                    .clipShape(Capsule())
                    .padding(.top, 7).padding(.bottom, 6)
                    .accessibilityHidden(true)
            }
            if !note.isEmpty {
                // ("Resets Tue 1:14 PM · As of 2 h ago": one line that wraps.)
                Text(note.joined(separator: " · "))
                    .font(.eden(size: 13)).foregroundStyle(EdenTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, fill == nil ? 3 : 0)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([[name, used].compactMap { $0 }.joined(separator: ", ")] + spoken).joined(separator: ". "))
    }
}

/// Sessions today: each one's name over its model and time, what it cost on the right.
struct UsageSessionsSection: View, Equatable {
    var sessions: [PhoneUsage.SessionCost]
    var fetched: Date
    /// What it says with no session to list (UsageText.noSessions).
    var empty: String
    var open: (Int) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.sessions == b.sessions && a.fetched == b.fetched && a.empty == b.empty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sessions today").font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.muted)
                .accessibilityAddTraits(.isHeader)
                .padding(EdgeInsets(top: 18, leading: 6, bottom: 8, trailing: 6))
            if sessions.isEmpty {
                Text(empty)
                    .font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .usageCard()
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                        UsageSessionRow(session: session, fetched: fetched, divided: index > 0) { open(session.id) }
                            .equatable()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .usageCard()
            }
        }
    }
}

/// One session today: "Fix share-sheet crash" over "Opus 5.5 · 38 min so far", "$1.42 ›".
struct UsageSessionRow: View, Equatable {
    var session: PhoneUsage.SessionCost
    var fetched: Date
    var divided: Bool
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool {
        a.session == b.session && a.fetched == b.fetched && a.divided == b.divided
    }

    /// The largest text sizes: the name and its line wrap, the cost goes under them.
    private var large: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title).font(.eden(size: 15, weight: .medium)).foregroundStyle(EdenTheme.ink)
                        .lineLimit(large ? 4 : 1)
                    if session.working {
                        // (its time goes on: this line alone redraws, once a minute)
                        TimelineView(.periodic(from: .now, by: 60)) { context in line(at: context.date) }
                    } else {
                        line(at: fetched)
                    }
                    if large { cost }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !large { cost }
                Image(systemName: "chevron.right").font(.eden(size: 13, weight: .semibold)).foregroundStyle(EdenTheme.chevron)
                    .padding(.leading, -4)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(minHeight: 47)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) {
            if divided { UsageRule().padding(.leading, 16) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.title), \(UsageText.sessionLine(session))\(session.waiting ? ", waiting for you" : ""), \(Money.text(session.cost))")
        .accessibilityHint("Opens the session")
        .accessibilityAddTraits(.isButton)
    }

    private var cost: some View {
        Text(Money.text(session.cost)).font(.eden(size: 15)).monospacedDigit().foregroundStyle(EdenTheme.ink)
    }

    private func line(at now: Date) -> some View {
        let seconds = UsageText.secondsNow(session, fetched: fetched, now: now)
        var words = AttributedString(UsageText.sessionLine(session, seconds: seconds))
        words.foregroundColor = EdenTheme.muted
        if session.waiting {
            var waiting = AttributedString(" · waiting for you")
            waiting.foregroundColor = GStatus.ink(.needsYou)
            words += waiting
        }
        return Text(words).font(.eden(size: 13)).lineLimit(large ? 4 : 1)
    }
}

// MARK: - The home's Usage button

/// Next to Settings on the home: today's cost on glass ("$4.51"), or, once a limit passes
/// 80 %, the limit in orange ("86% used"). It opens Usage.
struct UsageButton: View {
    /// The gauge alone (the largest text sizes, where the home's header has no room for the
    /// words beside the Inbox and the Queue: VoiceOver still says them).
    var compact = false
    @Environment(EdenCodeStore.self) private var store
    /// The gauge's box, 18 pt as the mockup draws it, growing with the words.
    @ScaledMetric(relativeTo: .subheadline) private var glyph: CGFloat = 18

    var body: some View {
        let said = UsageText.button(store.usage)
        Button { if SwipeGuard.allowsTap() { store.show(.usage) } } label: {
            HStack(spacing: 7) {
                GaugeGlyph()
                    .stroke(said.warn ? EdenTheme.needsInk : EdenTheme.ink,
                            style: StrokeStyle(lineWidth: glyph / 12, lineCap: .round, lineJoin: .round))
                    .frame(width: glyph, height: glyph)
                    .accessibilityHidden(true)
                if !compact {
                    Text(said.text).font(.eden(size: 15, weight: .semibold)).monospacedDigit().lineLimit(1)
                }
            }
            .foregroundStyle(said.warn ? EdenTheme.needsInk : EdenTheme.ink)
            .padding(.leading, compact ? 12 : 13).padding(.trailing, compact ? 12 : 15)
            .frame(minWidth: 44, minHeight: 44)
            .background {
                if said.warn { Capsule().fill(EdenTheme.orange.opacity(0.16)) }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .gGlass(Capsule(), interactive: true)
        .accessibilityLabel(said.label)
        .accessibilityHint("Opens Usage")
        .accessibilityIdentifier("usage.button")
    }
}

/// The Usage button's gauge, the mockup's own (usage.css --ic-gauge, a 24 pt box): an open
/// dial (M5.2 18.6 A9 9 0 1 1 18.8 18.6), its needle (M12 14.2 L8.4 9.6) and the needle's hub.
struct GaugeGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        // The dial: radius 9 through (5.2, 18.6) and (18.8, 18.6), the long way over the top.
        let lift = (81 - 6.8 * 6.8).squareRoot()  // (the centre sits this far above the ends)
        let start = atan2(lift, -6.8)  // (y grows downward: the lower left end, at 139°)
        // (on through the left, the top and the right to the lower right end, at 41°: all but
        // the gap of 2 × 139° − 180° at the bottom)
        path.addRelativeArc(center: p(12, 18.6 - lift), radius: 9 * s, startAngle: .radians(start),
                            delta: .radians(3 * .pi - 2 * start))
        path.move(to: p(12, 14.2))
        path.addLine(to: p(8.4, 9.6))
        path.addEllipse(in: CGRect(x: p(12, 14.2).x - 1.3 * s, y: p(12, 14.2).y - 1.3 * s, width: 2.6 * s, height: 2.6 * s))
        return path
    }
}

// MARK: - The Mac's line at the foot of home, and the card while it sleeps

/// How the phone reaches the Mac, in one quiet line at the foot of home: "Connected to
/// MacBook Air", "… through the relay"; orange "Reconnecting… MacBook Air is asleep" (a moon)
/// when the Mac said it went to sleep. A tap switches Mac or pairs another, as the drawer's
/// Mac did.
struct MacLine: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("MacLine")
        let link = store.link
        let words = link.line(mac: store.current?.macLabel ?? "your Mac")
        Menu {
            ForEach(store.macs, id: \.baseURL) { mac in
                Button { store.select(mac) } label: {
                    if store.current.map({ PairingStore.same($0, mac) }) ?? false {
                        Label(mac.macLabel, systemImage: "checkmark")
                    } else {
                        Text(mac.macLabel)
                    }
                }
            }
            Divider()
            Button { store.showPairing = true } label: { Label("Pair another Mac", systemImage: "plus") }
        } label: {
            HStack(spacing: 6) {
                mark(link)
                // (One line in the band under the new-session bar; at the largest text sizes it
                // ends the list instead, where it wraps: HomeList.)
                Text(words).font(.eden(size: 12)).multilineTextAlignment(.center)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(link.calm ? EdenTheme.muted : GStatus.ink(.needsYou))
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel(words)
        .accessibilityHint("Switch Mac or pair another")
        .accessibilityIdentifier("mac.line")
    }

    @ViewBuilder private func mark(_ link: MacLink) -> some View {
        switch link {
        case .asleep:
            Image(systemName: "moon.fill").font(.eden(size: 11)).accessibilityHidden(true)
        case .direct, .relay:
            Circle().fill(EdenTheme.green).frame(width: 6, height: 6).accessibilityHidden(true)
        case .connecting:
            Circle().fill(EdenTheme.chevron).frame(width: 6, height: 6).accessibilityHidden(true)
        case .offline:
            Image(systemName: "wifi.slash").font(.eden(size: 11)).accessibilityHidden(true)
        case .unreachable, .switchedOff:
            Image(systemName: "exclamationmark.circle.fill").font(.eden(size: 11)).accessibilityHidden(true)
        }
    }
}

/// The words of the wake card: which sessions the Mac's sleep holds.
enum WakeWords {
    static let title = "Wake your Mac to carry on"

    /// "Open its lid or press a key. **Fix share-sheet crash** and **VoiceOver labels** are
    /// paused until it wakes." Each part, and whether it's a session's name (drawn heavier).
    static func body(_ names: [String]) -> [(text: String, name: Bool)] {
        var parts: [(String, Bool)] = [("Open its lid or press a key.", false)]
        switch names.count {
        case 0: return parts
        case 1:
            parts += [(" ", false), (names[0], true), (" is paused until it wakes.", false)]
        case 2:
            parts += [(" ", false), (names[0], true), (" and ", false), (names[1], true), (" are paused until it wakes.", false)]
        default:
            let more = names.count - 2
            parts += [(" ", false), (names[0], true), (", ", false), (names[1], true),
                      (" and \(more) more are paused until it wakes.", false)]
        }
        return parts
    }

    static func plain(_ names: [String]) -> String { body(names).map(\.text).joined() }
}

/// While the Mac sleeps, what to do takes New session's place at the thumb: wake it (open its
/// lid or press a key), Try again, or Tell me when it's back (a notification when it wakes).
struct WakeCard: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let names = store.pausedByAsleep.map(\.title)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "moon.fill")
                    .font(.eden(size: 15))
                    .foregroundStyle(EdenTheme.needsInk)
                    .frame(width: 30, height: 30)
                    .background(EdenTheme.orange.opacity(0.16), in: .rect(cornerRadius: 9, style: .continuous))
                    .accessibilityHidden(true)
                Text(WakeWords.title).font(.eden(size: 17, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(words(names)).font(.eden(size: 14)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            RatioRow(ratio: 1.6, spacing: 8, least: 44) {  // (ApprovalSheet's: 1 : 1.6, as the mockup)
                Button { store.recover() } label: {
                    Text("Try again").font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8)
                        .background(EdenTheme.fill, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(PressScale(scale: 0.97))
                .accessibilityHint("Asks your Mac again")
                Button { store.askToBeToldWhenBack() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: store.tellWhenBack ? "bell.fill" : "bell").font(.eden(size: 15)).accessibilityHidden(true)
                        Text(store.tellWhenBack ? "Eden Code will tell you" : "Tell me when it’s back")
                            .font(.eden(size: 15, weight: .semibold)).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 10)
                    .background(EdenTheme.accentFill, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(PressScale(scale: 0.97))
                .disabled(store.tellWhenBack)
                .accessibilityHint("A notification when your Mac wakes")
            }
            .padding(.top, 14)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gGlass(RoundedRectangle(cornerRadius: 28, style: .continuous), white: 0.55, shadowRadius: 20, shadowY: 16, shadowOpacity: 0.30)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your Mac is asleep")
        .accessibilityIdentifier("wake.card")
    }

    private func words(_ names: [String]) -> AttributedString {
        var out = AttributedString()
        for part in WakeWords.body(names) {
            var piece = AttributedString(part.text)
            piece.foregroundColor = part.name ? EdenTheme.ink2 : EdenTheme.muted
            if part.name { piece.font = .eden(size: 14, weight: .medium) }
            out += piece
        }
        return out
    }
}
