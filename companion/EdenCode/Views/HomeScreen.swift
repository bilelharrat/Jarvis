import SwiftUI
import UIKit

/// The iPhone's home (the redesign's 1 A, the owner's pick, 2026-11-11; 01-home-a.png): the
/// sessions, full screen. Needs you first, with the question asked; Working, each with its live
/// step and how long that step has run; then Recent. Search at the top (its own screen), the
/// Inbox and the Queue as two counters beside Settings, the new-session bar at the thumb (9 B)
/// and the Mac as one quiet line at the foot. A row swiped left shows Stop and Archive; a tap
/// pushes its session. Each piece reads only what it shows: a key typed in the bar draws the
/// bar's field, a poll that changes one session draws that row.
struct HomeScreen: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let _ = BodyCount.tick("HomeScreen")
        HomeList()
            .safeAreaBar(edge: .top, spacing: 0) {
                HomeHeader()
                    .padding(.top, 5)
                    .padding(.bottom, 6)
                    .background { GBarScrim(edge: .top) }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                NewTaskBar()
                    .padding(.top, 6)
                    .background { GBarScrim(edge: .bottom) }
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
            .background { EdenBackground() }
            .background { SystemBackSwipe(depth: store.path.count) { [weak store] in store?.path.count == 1 } }
            .toolbar(.hidden, for: .navigationBar)
            // (Under the full-screen search the list isn't there for VoiceOver: it read the
            // sessions behind the search's own. Set here, inside the stack: on the stack it
            // didn't reach the list.)
            .accessibilityHidden(store.searching)
    }
}

// MARK: - The header

/// Settings on the left; the Inbox and the Queue as two counters in one glass capsule on the
/// right (iOS 26 groups neighbouring bar buttons into one piece of glass).
struct HomeHeader: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let _ = BodyCount.tick("HomeHeader")
        HStack(spacing: 10) {
            GCircleButton(glyph: GearGlyph(), label: "Settings") { store.show(.settings) }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                counter("Inbox", symbol: "tray", count: store.home.attention.count, orange: true) { store.show(.inbox) }
                counter("Queue", symbol: "list.bullet", count: store.todos.cards.filter(\.waiting).count, orange: false) { store.show(.queue) }
            }
            .padding(.horizontal, 6)
            .gGlass(Capsule(), interactive: true)
        }
        .padding(.horizontal, 16)
    }

    private func counter(_ title: String, symbol: String, count: Int, orange: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.eden(size: 17, weight: .medium))
                    .foregroundStyle(EdenTheme.ink)
                if count > 0 {
                    HomeBadge(count: count, orange: orange, height: 20)
                }
            }
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.94))
        .accessibilityLabel(count > 0 ? "\(title), \(count)" : title)
    }
}

/// A count on a capsule: white on orange for what waits on the owner, grey otherwise.
struct HomeBadge: View {
    var count: Int
    var orange: Bool
    var height: CGFloat

    var body: some View {
        Text("\(count)")
            .font(.eden(size: height > 19 ? 12 : 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(orange ? .white : EdenTheme.muted)
            .padding(.horizontal, 6)
            .frame(minWidth: height, minHeight: height)
            .background(orange ? EdenTheme.orange : EdenTheme.fill, in: .capsule)
            .accessibilityHidden(true)
    }
}

// MARK: - The list

/// "Sessions", the search field, then one glass group for each of Needs you, Working and
/// Recent. A List, so its rows are made as they scroll into sight and swipe as iOS's do.
struct HomeList: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("HomeList")
        let home = store.home
        let sections = home.homeSections()
        List {
            // (Edge to edge of the list's 16 pt margins, as the groups' glass is: "Sessions" 4 pt
            // in, the search field as wide as the groups, 01-home-a.)
            Section {
                Text("Sessions")
                    .font(.eden(size: 34, weight: .bold))
                    .tracking(0.2)
                    .foregroundStyle(EdenTheme.ink)
                    // (One word: at the largest text sizes it gets smaller, never broken in two.)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                    .listRowInsets(EdgeInsets())
                HomeSearchField()
                    .padding(.top, 8)
                    .listRowInsets(EdgeInsets())
                if store.issue != nil || store.problem != nil {
                    StoreProblemBanner()
                        .padding(.top, 10)
                        .listRowInsets(EdgeInsets())
                }
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listSectionSeparator(.hidden)

            ForEach(sections) { section in
                Section {
                    ForEach(section.sessions) { session in
                        row(session, in: section.kind, home: home)
                    }
                } header: {
                    HomeSectionTitle(title: section.title)
                }
            }

            if store.loaded && sections.isEmpty {
                Section {
                    Text("No sessions yet. Describe a task below to start one.")
                        .font(.eden(size: 15))
                        .foregroundStyle(EdenTheme.muted)
                        .padding(.vertical, 6)
                }
                .listRowBackground(HomeRowGlass(dark: scheme == .dark))
            }

            if !home.exterminator.isEmpty {
                Section {
                    ForEach(home.exterminator) { run in
                        Button { if let id = run.taskID { store.open(session: id) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(run.project).font(.eden(size: 16, weight: .medium)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                                Text(run.line).font(.eden(size: 13.5)).foregroundStyle(EdenTheme.muted).lineLimit(2)
                            }
                            .padding(.vertical, 4)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(HomeRowGlass(dark: scheme == .dark))
                    }
                } header: {
                    HomeSectionTitle(title: "Exterminator Mode")
                }
            }

            if typeSize.isAccessibilitySize {
                // The largest text sizes: the Mac's line ends the list (the new-session bar
                // would otherwise hold three lines of it over the sessions).
                Section {
                    HomeMacLine()
                        .listRowInsets(EdgeInsets())
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .listSectionSpacing(0)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        // (Inset-grouped lists leave 35 pt over their first group: "Sessions" sits just under
        // the header instead, as 01-home-a has it.)
        .contentMargins(.top, 0, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 1)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await store.refreshAll() }
    }

    /// One session: the row (drawn again only when what it shows changes), and Stop and
    /// Archive on a swipe to the left: Stop while it works or waits mid-turn, Archive unless it
    /// waits on the owner (that one stays on the list until it's answered: archiving it would
    /// do nothing you could see).
    private func row(_ session: PhoneSummary, in kind: PhoneHome.HomeSection.Kind, home: PhoneHome) -> some View {
        let live = kind != .recent
        let fresh = store.freshSession == session.id
        return HomeRow(session: session, kind: kind, question: kind == .needsYou ? home.question(for: session) : nil,
                       cards: kind == .needsYou ? home.cardCount(for: session) : 0, fresh: fresh)
            .equatable()
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowBackground(HomeRowGlass(dark: scheme == .dark, lit: fresh))
            .listRowSeparatorTint(EdenTheme.ink.opacity(0.13))
            .alignmentGuide(.listRowSeparatorLeading) { _ in 40 }
            // (iOS offers a row's swipe actions to VoiceOver as its actions too.)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if kind != .needsYou {
                    Button { Task { await store.archive(session: session.id) } } label: {
                        Label("Archive", systemImage: "archivebox")
                    }
                    .tint(Color(light: 0x5856D6, dark: 0x5E5CE6))
                }
                if live {
                    Button { Task { await store.stop(session: session.id) } } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .tint(EdenTheme.red)
                }
            }
    }
}

/// A group's title over its glass ("Needs you", "Working", "Recent").
struct HomeSectionTitle: View {
    var title: String

    var body: some View {
        Text(title)
            .font(.eden(size: 13, weight: .semibold))
            // (The mockup's grey #8E8E93 is under AA on the glass; the drawer's day headings
            // and search groups use this grey, 2026-11-11.)
            .foregroundStyle(EdenTheme.muted)
            .textCase(nil)
            // (14 pt in from the glass's edge, as the mockup's .sec-h: the list's own header
            // inset is 16.5.)
            .padding(.leading, -2.5)
            .padding(.top, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A row's share of its group's glass: the mockups' milky white (half of it: the wallpaper
/// shows through, as through the glass), smoky in dark. Plain colour: the wallpaper under it
/// is a soft gradient a blur wouldn't change, and the list scrolls with nothing to blur.
struct HomeRowGlass: View {
    var dark: Bool
    var lit = false

    var body: some View {
        ZStack {
            (dark ? Color(UIColor(hex: 0x2A2F45, alpha: 0.46)) : Color.white.opacity(0.5))
            if lit { EdenTheme.accent.opacity(0.09) }
        }
    }
}

/// One session on the list (01-home A): its mark (a dot for where it is, a spinner while it
/// works), the name and when, then one line of where it is, coloured, and its project, quiet.
/// A tap pushes the session. Equatable on what it shows, so a poll that changes another
/// session (or a key typed in the bar) leaves it alone; a working one's time counts up by
/// itself (Text(timerInterval:), drawn by the system), the others' once a minute.
struct HomeRow: View, Equatable {
    let session: PhoneSummary
    let kind: PhoneHome.HomeSection.Kind
    let question: String?
    let cards: Int
    let fresh: Bool
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: HomeRow, b: HomeRow) -> Bool {
        a.session == b.session && a.kind == b.kind && a.question == b.question && a.cards == b.cards && a.fresh == b.fresh
    }

    var body: some View {
        let _ = BodyCount.tick("HomeRow")
        Button { store.open(session: session.id) } label: {
            HStack(alignment: .top, spacing: 12) {
                mark
                    .frame(width: 14, height: 20)
                    .padding(.top, typeSize.isAccessibilitySize ? 4 : 0)
                if typeSize.isAccessibilitySize {
                    // The biggest sizes: the name, its line and its time each on their own
                    // lines, wrapping rather than cut short.
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.title).font(.eden(size: 16, weight: .medium)).foregroundStyle(EdenTheme.ink)
                        line.lineLimit(4)
                        HStack(spacing: 8) {
                            when
                            if cards > 0 { HomeBadge(count: cards, orange: true, height: 18) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(session.title)
                                .font(.eden(size: 16, weight: .medium))
                                .foregroundStyle(EdenTheme.ink)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            when
                        }
                        HStack(spacing: 8) {
                            line
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if cards > 0 { HomeBadge(count: cards, orange: true, height: 18) }
                        }
                    }
                }
            }
            .padding(EdgeInsets(top: 11, leading: 14, bottom: 11, trailing: 16))
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .contentShape(.rect)
        }
        // (The list's own button style: the row lights up under the finger, as iOS's rows do.)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the session")
    }

    // MARK: Its pieces

    @ViewBuilder private var mark: some View {
        if kind == .working {
            Spinner(size: 13)
        } else {
            Circle().fill(dotColour).frame(width: 9, height: 9)
        }
    }

    private var dotColour: Color {
        switch kind {
        case .needsYou: EdenTheme.orange
        case .working: EdenTheme.accent
        case .recent:
            switch session.status {
            case .done: EdenTheme.green
            case .failed: EdenTheme.red
            default: EdenTheme.chevron
            }
        }
    }

    /// A working one's step time, counting up (blue); the others' "9 min", "Yesterday".
    @ViewBuilder private var when: some View {
        if kind == .working, let since = session.stepSince {
            Text(timerInterval: since...Date.distantFuture, countsDown: false)
                .font(.eden(size: 13))
                .monospacedDigit()
                .foregroundStyle(EdenTheme.accent)
                .fixedSize()
        } else {
            TimelineView(.everyMinute) { context in
                Text(HomeTime.when(session.updatedAt, now: context.date))
                    .font(.eden(size: 13))
                    .monospacedDigit()
                    .foregroundStyle(EdenTheme.muted)
                    .fixedSize()
            }
        }
    }

    /// "Can I add the passkeys table? · askeden": where it is in its colour, the project quiet.
    private var line: Text {
        let (words, colour) = status
        let project = session.project.isEmpty ? "" : " · \(session.project)"
        let said: Text = colour.map { Text("\(Text(words).foregroundStyle($0))\(Text(project).foregroundStyle(EdenTheme.muted))") }
            ?? Text(words + project).foregroundStyle(EdenTheme.muted)
        return said.font(.eden(size: 13.5))
    }

    /// Where it is, and its colour (nil: quiet, as resting is).
    private var status: (String, Color?) {
        switch kind {
        case .needsYou:
            return (question ?? GStatus.word(.needsYou), GStatus.ink(.needsYou))
        case .working:
            return (session.step.isEmpty ? GStatus.drawerWord(.working) : session.step, EdenTheme.accent)
        case .recent:
            switch session.status {
            case .done:
                let today = session.updatedAt.map { Calendar.current.isDateInToday($0) } ?? false
                return (today ? GStatus.drawerWord(.done) : GStatus.word(.done), EdenTheme.checkGreen)
            case .failed:
                return (GStatus.word(.failed), EdenTheme.failInk)
            default:
                return (GStatus.word(session.status == .unknown ? .resting : session.status), nil)
            }
        }
    }

    /// One sentence for VoiceOver: the name, where it is, its project, and when.
    private var spoken: String {
        var parts = [session.title, status.0]
        if !session.project.isEmpty { parts.append("in \(session.project)") }
        if kind == .working, let since = session.stepSince {
            parts.append("for \(HomeTime.spoken(since: since))")
        } else if session.updatedAt != nil {
            parts.append(HomeTime.ago(session.updatedAt))
        }
        if cards > 1 { parts.append("\(cards) questions waiting") }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Search

/// The list's search field: a tap opens the search over the whole screen (SearchScreen); its
/// mic opens it listening.
struct HomeSearchField: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 0) {
            Button { store.openSearch() } label: {
                HStack(spacing: 8) {
                    SearchGlyph()
                        .stroke(EdenTheme.muted, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .frame(width: 16, height: 16)
                    Text("Search").font(.eden(size: 16)).foregroundStyle(EdenTheme.muted)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search sessions, chats and code")
            Button { store.openSearch(listening: true) } label: {
                Image(systemName: "mic")
                    .font(.eden(size: 15, weight: .medium))
                    .foregroundStyle(EdenTheme.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search by voice")
        }
        // (A 40 pt field whose two buttons are 44 pt targets.)
        .padding(.vertical, -2)
        .frame(minHeight: 40)
        .background(dark ? Color.white.opacity(0.08) : Color.white.opacity(0.62), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.12 : 1), location: 0), .init(color: .clear, location: 0.12)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - The Mac

/// The Mac in use, as one quiet line at the foot: connected (through the relay when it is),
/// connecting, or what's wrong. A tap switches Mac or pairs another, as the drawer's did.
struct HomeMacLine: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("HomeMacLine")
        let state = connection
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
                Circle().fill(state.dot).frame(width: 6, height: 6)
                Text(state.text)
                    .font(.eden(size: 12))
                    .foregroundStyle(EdenTheme.muted)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("\(state.text). Switch Mac")
    }

    private var connection: (text: String, dot: Color) {
        let mac = store.current?.macLabel ?? "your Mac"
        if store.switchedOff { return ("Eden Code is turned off on \(mac)", EdenTheme.orange) }
        if store.problem != nil { return ("Can’t reach \(mac)", EdenTheme.orange) }
        if !store.loaded { return ("Connecting to \(mac)…", EdenTheme.chevron) }
        return (store.relayed ? "Connected to \(mac) through the relay" : "Connected to \(mac)", EdenTheme.green)
    }
}

// MARK: - Back

/// The iPhone's back button in a session (01-home A-2): ‹ on a glass capsule and, when other
/// sessions wait on the owner, how many.
struct BackToSessions: View {
    var others: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left")
                    .font(.eden(size: 18, weight: .semibold))
                    .foregroundStyle(EdenTheme.ink)
                if others > 0 {
                    HomeBadge(count: others, orange: true, height: 20)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, others > 0 ? 12 : 14)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.capsule)
        }
        .buttonStyle(PressScale(scale: 0.94))
        // (Its own width, ‹ and the count side by side, 63 pt: the title pill beside it gives
        // way, never this. Squeezed to 44 the count sat on the ‹.)
        .fixedSize(horizontal: true, vertical: false)
        .gGlass(Capsule(), interactive: true)
        .accessibilityLabel(others > 0 ? "Sessions, \(others) need\(others == 1 ? "s" : "") you" : "Sessions")
    }
}

/// The system's back swipe from the left edge, kept with the navigation bar hidden (hiding it
/// turns the swipe off: 2026-11-11, it did nothing). Only while `allowed` says (a session on
/// top: the Changes page has its own swipe, ChangesScreen).
struct SystemBackSwipe: UIViewControllerRepresentable {
    /// How deep the stack is: each push or pop takes the swipe again (a push can hand it back
    /// to the navigation controller's own delegate, which refuses it with the bar hidden).
    var depth: Int
    var allowed: () -> Bool

    func makeUIViewController(context: Context) -> Probe { Probe() }

    func updateUIViewController(_ probe: Probe, context: Context) {
        probe.allowed = allowed
        DispatchQueue.main.async { probe.take() }
    }

    final class Probe: UIViewController, UIGestureRecognizerDelegate {
        var allowed: () -> Bool = { true }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
            view.isHidden = true
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            take()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            take()
        }

        func take() {
            guard let pop = navigationController?.interactivePopGestureRecognizer else { return }
            if pop.delegate !== self { pop.delegate = self }
            pop.isEnabled = true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1 && allowed()
        }
    }
}
