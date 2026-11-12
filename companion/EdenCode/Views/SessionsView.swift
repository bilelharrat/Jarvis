import SwiftUI

/// The sessions drawer (G2, GDrawer.dc.html): a pane of glass 320 pt wide from the left, over
/// the session. Search (the Mac's ⌘K search, SessionSearch: what it finds replaces the list
/// while words are typed), New session, then ONE flat list grouped Today, Yesterday and Earlier:
/// each a name and, today, one coloured word (orange "Needs your OK", blue "Working…" with a
/// spinner, green "Done"), the open one lit. What waits on the owner leads Today. Below: the
/// Inbox and the Queue, then the Mac in use (tap to switch or pair another) and Settings.
struct SessionDrawer: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    /// Regular: the iPad's sidebar, which keeps its own foot (redesign 8 A is the iPhone's).
    @Environment(\.horizontalSizeClass) private var width
    /// The search field has the keyboard.
    @FocusState private var typing: Bool

    private var dark: Bool { scheme == .dark }

    var body: some View {
        let _ = BodyCount.tick("SessionDrawer")
        // The list scrolls in its own region, clipped, fading out just above the Inbox, the
        // Queue and the Mac, which stay pinned below it (on TestFlight 2 the last sessions
        // drew over them).
        VStack(alignment: .leading, spacing: 0) {
            top
            list
                .frame(maxHeight: .infinity)
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18)
                    }
                }
                .clipped()
                .layoutPriority(-1)
            // While a search is typed, its results take the room the keyboard leaves; once the
            // keyboard goes, the Inbox, the Queue, the Mac and Settings are back under them (they
            // stayed hidden for as long as any words did, Settings with them: 2026-11-11 review).
            if !(store.search.active && typing) {
                shortcuts
                    .padding(.top, 6)
                    .overlay(alignment: .top) {
                        Rectangle().fill(EdenTheme.divider).frame(height: 1).padding(.horizontal, 18)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                footer
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxHeight: .infinity)
        .background { pane }
    }

    // MARK: - Search and New session

    private var top: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The Mac's ⌘K search (SessionSearch): the field alone redraws as keys come.
            DrawerSearchField(search: store.search, focus: $typing)
            if let project = store.search.project {
                SearchProjectChip(project: project, search: store.search)
            }
            // (On the iPhone, while the Mac sleeps, the wake card at the foot takes its place:
            // a new session can't start then.)
            if !phone || store.link != .asleep {
                newSession
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 9)
        .padding(.bottom, 10)
    }

    private var newSession: some View {
        Button { if SwipeGuard.allowsTap() { store.startNew() } } label: {
            HStack(spacing: 12) {
                PencilGlyph()
                    .stroke(EdenTheme.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 20, height: 20)
                Text("New session").font(.eden(size: 16, weight: .semibold)).foregroundStyle(EdenTheme.ink)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - The list

    private var groups: [PhoneHome.DrawerGroup] { store.home.drawerGroups() }

    private var list: some View {
        ScrollView {
            // A stack of its own for each: rows of one kept in the same stack for the other's
            // (a session in both) kept their VoiceOver words from before (iOS 27).
            if store.search.active {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if store.link.bannerShows(phone: phone) {
                        StoreProblemBanner().padding(.horizontal, 2).padding(.bottom, 6)
                    }
                    SearchResultsView()
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 20)
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if store.link.bannerShows(phone: phone) {
                        StoreProblemBanner().padding(.horizontal, 2).padding(.bottom, 6)
                    }
                    sessions
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 20)
            }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await store.refreshAll() }
    }

    /// Nothing searched: every session, Today, Yesterday and Earlier (G2), the most recent first.
    @ViewBuilder private var sessions: some View {
        ForEach(Array(groups.enumerated()), id: \.element.title) { index, group in
            Text(group.title)
                .font(.eden(size: 13, weight: .semibold))
                .foregroundStyle(EdenTheme.muted)
                .padding(EdgeInsets(top: index == 0 ? 10 : 14, leading: 12, bottom: 4, trailing: 12))
                .accessibilityAddTraits(.isHeader)
            ForEach(group.sessions) { session in
                DrawerRow(session: session, showsStatus: group.title == "Today",
                          waiting: store.home.needsYou(session), current: session.id == store.openSession,
                          paused: asleep && session.status == .working) {
                    store.open(session: session.id)
                }
            }
        }
        if store.loaded && groups.isEmpty {
            Text("No sessions yet. Start one with New session.")
                .font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                .padding(12)
        }
        if !store.home.exterminator.isEmpty { exterminator }
    }

    private var exterminator: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Exterminator Mode")
                .font(.eden(size: 13, weight: .semibold)).foregroundStyle(EdenTheme.muted)
                .padding(EdgeInsets(top: 14, leading: 12, bottom: 4, trailing: 12))
                .accessibilityAddTraits(.isHeader)
            ForEach(store.home.exterminator) { run in
                Button { if let id = run.taskID { store.open(session: id) } } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(run.project).font(.eden(size: 16)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                        Text(run.line).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted).lineLimit(1)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Inbox and Queue

    private var shortcuts: some View {
        VStack(spacing: 0) {
            shortcut("Inbox", symbol: "tray", count: store.home.attention.count, tint: EdenTheme.orange) { store.show(.inbox) }
            shortcut("Queue", symbol: "list.bullet", count: store.todos.cards.filter(\.waiting).count, tint: EdenTheme.chevron) { store.show(.queue) }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private func shortcut(_ title: String, symbol: String, count: Int, tint: Color, action: @escaping () -> Void) -> some View {
        Button { if SwipeGuard.allowsTap() { action() } } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.eden(size: 14, weight: .medium)).foregroundStyle(EdenTheme.muted).frame(width: 20)
                Text(title).font(.eden(size: 15)).foregroundStyle(EdenTheme.ink)
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.eden(size: 12, weight: .semibold))
                        .foregroundStyle(tint == EdenTheme.chevron ? EdenTheme.muted : .white)
                        .padding(.horizontal, 7).frame(minWidth: 20, minHeight: 20)
                        .background(tint == EdenTheme.chevron ? EdenTheme.fill : tint, in: .capsule)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "\(title), \(count)" : title)
    }

    /// The iPhone's layout (an iPad app in a narrow Split View too); the iPad's sidebar isn't.
    private var phone: Bool { width != .regular }

    /// The Mac said it went to sleep (the iPhone's layout: its working sessions show as paused).
    private var asleep: Bool { phone && store.link == .asleep }

    // MARK: - The Mac and Settings

    @ViewBuilder private var footer: some View {
        if phone { PhoneDrawerFoot() } else { macAndSettings }
    }

    /// The iPad's (and, before the iPhone's redesign, the iPhone's): the Mac in use with how
    /// it's connected, and Settings.
    private var macAndSettings: some View {
        HStack(spacing: 10) {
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
                HStack(spacing: 10) {
                    EdenMarkTile(size: 32, mark: 16, radius: 16, line: 1.2)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(store.current?.macLabel ?? "Your Mac").font(.eden(size: 15, weight: .medium)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                        Text(connection.text).font(.eden(size: 12)).foregroundStyle(connection.ink)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .accessibilityLabel("\(store.current?.macLabel ?? "Your Mac"), \(connection.text). Switch Mac")
            Button { if SwipeGuard.allowsTap() { store.show(.settings) } } label: {
                GearGlyph()
                    .stroke(EdenTheme.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 18, height: 18)
                    .frame(width: 36, height: 36)
                    .background(EdenTheme.fill.opacity(0.86), in: .circle)
            }
            .buttonStyle(PressScale(scale: 0.94))
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .overlay(alignment: .top) { Rectangle().fill(EdenTheme.divider).frame(height: 1) }
    }

    private var connection: (text: String, ink: Color) {
        if store.switchedOff { return ("Turned off on the Mac", EdenTheme.needsInk) }
        if store.problem != nil { return ("Can’t reach it", EdenTheme.needsInk) }
        if !store.loaded { return ("Connecting…", EdenTheme.muted) }
        return ("Connected", EdenTheme.muted)
    }

    // MARK: - The glass

    /// GDrawer's pane: white 38 % over a 40 pt blur, a bright right edge, a shadow to the right.
    private var pane: some View {
        Rectangle()
            .fill(dark ? Color(UIColor(hex: 0x1E2236, alpha: 0.55)) : Color.white.opacity(0.38))
            // The clear glass: the wallpaper shows through, as in the mockup.
            .glassEffect(.clear, in: .rect)
            .overlay(alignment: .trailing) {
                Rectangle().fill(Color.white.opacity(dark ? 0.10 : 0.7)).frame(width: 1)
            }
            .shadow(color: dark ? .black.opacity(0.5) : Color(UIColor(hex: 0x283C78, alpha: 0.18)), radius: 22, x: 16)
            .ignoresSafeArea()
    }
}

/// The iPhone drawer's foot (redesign 8 A, until the home is the session list): Settings and
/// today's cost beside it (the Usage button), the wake card while the Mac sleeps, and the
/// Mac's line saying how the phone reaches it.
struct PhoneDrawerFoot: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                GCircleButton(glyph: GearGlyph(), label: "Settings") { if SwipeGuard.allowsTap() { store.show(.settings) } }
                UsageButton()
                Spacer(minLength: 0)
            }
            if store.link == .asleep {
                WakeCard().padding(.top, 8)
            }
            MacLine()
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .overlay(alignment: .top) { Rectangle().fill(EdenTheme.divider).frame(height: 1) }
    }
}

/// One session in the drawer: its name and (today) its one coloured word, the dot or spinner
/// at the end; the open one sits on a lighter glass. paused: it was working when the Mac went
/// to sleep (a moon, "Paused while your Mac sleeps").
struct DrawerRow: View {
    var session: PhoneSummary
    var showsStatus: Bool
    var waiting: Bool
    var current: Bool
    var paused = false
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme

    static let pausedWord = "Paused while your Mac sleeps"

    private var status: CodeStatus { waiting ? .needsYou : session.status }
    private var word: String {
        if paused { return Self.pausedWord }
        return GStatus.showsIndicator(status) ? GStatus.drawerWord(status) : GStatus.restingLine(session.updatedAt)
    }

    var body: some View {
        let _ = BodyCount.tick("DrawerRow")
        // (A swipe that shuts the drawer from this row isn't a tap on it: SwipeGuard.)
        Button { if SwipeGuard.allowsTap() { action() } } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.title).font(.eden(size: 16)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                    if showsStatus {
                        // (the paused words wrap at large text sizes rather than lose their end)
                        Text(word).font(.eden(size: 13)).foregroundStyle(paused ? EdenTheme.muted : GStatus.ink(status))
                            .lineLimit(paused ? 3 : 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showsStatus && GStatus.showsIndicator(status) { indicator }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background {
                if current {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(scheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(scheme == .dark ? 0.15 : 1), location: 0), .init(color: .clear, location: 0.1)],
                                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.title), \(word)")
        .accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var indicator: some View {
        if paused {
            Image(systemName: "moon.fill").font(.eden(size: 12)).foregroundStyle(EdenTheme.chevron).accessibilityHidden(true)
        } else if status == .working {
            Spinner(size: 14)
        } else {
            Circle().fill(EdenTheme.dot(status)).frame(width: 9, height: 9).accessibilityHidden(true)
        }
    }
}

/// Today's spending and the 5-hour window.
struct UsageGlance: View {
    var usage: PhoneUsage?

    var body: some View {
        HStack(spacing: 10) {
            tile("Today", usage.map { Money.text($0.today) + ($0.dayCap > 0 ? " of \(Money.text($0.dayCap))" : "") } ?? "$ —")
            tile(usage?.fiveHour?.label ?? "5-hour limit", usage?.fiveHour?.percent.map { "\(Int($0.rounded()))%" } ?? "—%")
        }
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
            Text(value).font(.eden(size: 22, weight: .bold)).foregroundStyle(EdenTheme.ink).minimumScaleFactor(0.6).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .gGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct ProblemBanner: View {
    var text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.eden(size: 13))
            .foregroundStyle(EdenTheme.ink)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(EdenTheme.orange.opacity(0.14), in: .rect(cornerRadius: 14))
    }
}

/// The connection's problem (EdenCodeProblem): what happened, what to do, and its button
/// (Try again, or Pair again when the Mac forgot this iPhone). Nothing when all is well.
struct StoreProblemBanner: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        if let issue = store.issue {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(issue.title).font(.eden(size: 14, weight: .semibold))
                        Text(issue.message).font(.eden(size: 13))
                    }
                } icon: {
                    Image(systemName: issue.kind == .offline ? "wifi.slash" : "exclamationmark.triangle.fill")
                }
                .foregroundStyle(EdenTheme.ink)
                .accessibilityElement(children: .combine)
                Button(issue.actionLabel) { store.recover() }
                    .font(.eden(size: 14, weight: .semibold))
                    .buttonStyle(.glass)
                    .accessibilityHint(issue.action == .pairAgain ? "Opens pairing" : "Asks your Mac again")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(EdenTheme.orange.opacity(0.14), in: .rect(cornerRadius: 14))
        } else if let problem = store.problem {
            ProblemBanner(text: problem)
        }
    }
}
