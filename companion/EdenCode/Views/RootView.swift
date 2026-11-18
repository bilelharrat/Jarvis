import SwiftUI

/// No tab bar. The iPhone opens on its list of sessions and pushes a session over it (the
/// redesign's 1 A, 2026-11-11: GHome); the iPad at full width keeps the G design's split
/// (IPadHome, or the Mac's own window). Pairing shows until a Mac is paired.
struct RootView: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.horizontalSizeClass) private var width
    /// The device's own text size (iOS's setting; the app's own is it moved by Settings'
    /// steps).
    @State private var system = EdenType.deviceSize()

    var body: some View {
        @Bindable var store = store
        // (First: the screens' fonts read it.)
        let size = EdenType.show(system: system, steps: store.textSteps)
        Group {
            if store.paired {
                VStack(spacing: 0) {
                    // Above the screen, not over it: the session's glass header ignores insets.
                    if store.demo && !Self.storeShots { DemoBar() }
                    // An iPad at full width gets the Mac window's layout; an iPhone (or an iPad
                    // app in a narrow Split View) keeps the G design.
                    if width == .regular {
                        // The Mac's own window (pixel for pixel the Mac app), except in the demo
                        // or when the owner chose the iPad's own layout.
                        if store.useMacWindow && !store.demo { MacWindowView() } else { IPadHome() }
                    } else {
                        GHome()
                    }
                }
                .background(EdenBackground())
            } else {
                PairingView(first: true)
            }
        }
        // Not while a panel (Settings, Usage…) is up: iOS shows one sheet at a time from here, so the panel shows
        // it over itself instead (PanelSheet). Before, "Pair another Mac" in Settings did nothing (the owner,
        // 2026-11-17: "the pair another Mac button doesn't even work").
        .sheet(isPresented: Binding(get: { store.showPairing && store.panel == nil }, set: { if !$0 { store.showPairing = false } })) {
            NavigationStack { PairingView(first: false) }.edenTextSize()
        }
        // The device's text size, every one up to AX5, moved by Settings › Text size (R3-85).
        // Each screen that uses Font.eden draws again when it changes (EdenType.shown is
        // observed), so an open sheet stays up; sheets take it with .edenTextSize(). A new
        // device size draws everything again, as before.
        .id(system)
        .dynamicTypeSize(size)
        .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in
            let now = EdenType.deviceSize()
            if now != system { system = now }
        }
    }

    /// The App Store's pictures (Debug builds only, -EDENCODEStoreShots): no demo strip.
    private static var storeShots: Bool {
        #if DEBUG
        EdenDebug.storeShots
        #else
        false
        #endif
    }
}

/// The demo's strip over every screen: it's sample data, nothing reaches a Mac, and the way out.
struct DemoBar: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    static let said = "Sample sessions. Nothing reaches a Mac."

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "play.rectangle.on.rectangle").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("Demo").font(.eden(size: 13, weight: .bold))
                // (At the largest text sizes the strip says "Demo" alone: its second line was
                // cut there, "Sample se…", and wrapped it would take a third of the screen.
                // VoiceOver still reads it.)
                if !typeSize.isAccessibilitySize {
                    Text(Self.said).font(.eden(size: 12)).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Demo. \(Self.said)")
            Spacer(minLength: 6)
            Button("Exit demo") { store.endDemo() }
                .font(.eden(size: 13, weight: .semibold))
                .buttonStyle(.glass)
                .accessibilityHint("Goes back to pairing with your Mac")
        }
        .foregroundStyle(EdenTheme.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(EdenTheme.orange.opacity(0.18))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Demo mode")
    }
}

/// How far the drawer was open. The iPhone's drawer went with the redesign's 1 A (2026-11-11:
/// the list of sessions is home); nothing sets these now, so what reads them (the session's
/// bars, the iPad's new-session screen, the input bar) stays as it is. They go once the other
/// redesign lanes, which edit those screens, are in.
private struct DrawerProgressKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct DrawerShowingKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var drawerProgress: CGFloat {
        get { self[DrawerProgressKey.self] }
        set { self[DrawerProgressKey.self] = newValue }
    }

    var drawerShowing: Bool {
        get { self[DrawerShowingKey.self] }
        set { self[DrawerShowingKey.self] = newValue }
    }
}

/// A swipe across the screen is never also a tap on what it started on. SwiftUI's buttons act
/// on any touch that ends inside them, and the drawer's swipe ran beside them (simultaneous,
/// so the lists still scrolled): swiping the drawer shut from a row opened that row's session
/// too (2026-11-11), and one that started on a card's Allow would have allowed it. A mostly
/// sideways move says so here; the buttons a swipe can start on ask before they act. (With
/// the drawer gone from the iPhone nothing reports a swipe now, so every tap is a tap.)
@MainActor
enum SwipeGuard {
    /// A finger is moving sideways across the screen now.
    private(set) static var swiping = false
    /// When the last sideways swipe lifted: its own touch-up comes just after (or before) it.
    private static var lifted = Date.distantPast
    /// When the finger last moved in a swipe.
    private static var lastMove = Date.distantPast
    static let settle: TimeInterval = 0.3
    /// A swipe that hasn't moved for this long is over, whether or not its end came. A drag's
    /// end never comes when the system takes its touch (the home bar's swipe between apps,
    /// Control Center, a call): left "under way", it kept Send, Steer, Stop, Allow and every
    /// row in the drawer from doing anything until another swipe ended (review, 2026-11-11).
    static let stale: TimeInterval = 1.0

    /// The finger moves mostly sideways (more than twice as far across as up or down).
    static func isSideways(_ translation: CGSize) -> Bool {
        abs(translation.width) > abs(translation.height) * 2
    }

    /// The finger moved in a swipe (each move, so one still going is never taken as over).
    static func moved(now: Date = Date()) {
        swiping = true
        lastMove = now
    }

    /// The touch that moved sideways lifted (nothing to do for one that didn't).
    static func ended(now: Date = Date()) {
        guard swiping else { return }
        swiping = false
        lifted = now
    }

    /// A tap now is a tap: no sideways swipe is under way or just lifted.
    static func allowsTap(now: Date = Date()) -> Bool {
        if swiping && now.timeIntervalSince(lastMove) > stale { ended(now: lastMove) }
        return !swiping && now.timeIntervalSince(lifted) > settle
    }

    /// For tests: as at launch.
    static func reset() {
        swiping = false
        lifted = .distantPast
        lastMove = .distantPast
    }
}

/// The screen's content moving aside for the drawer: inert now (drawerProgress stays 0).
struct DrawerShift: ViewModifier {
    @Environment(\.drawerProgress) private var progress

    func body(content: Content) -> some View {
        content
            .offset(x: GHome.push * progress)
            .blur(radius: progress)
            .allowsHitTesting(progress == 0)
            .accessibilityHidden(progress > 0)
    }
}

extension View {
    /// The screen's content moving aside for the drawer (DrawerShift): inert now.
    func movesForDrawer() -> some View {
        modifier(DrawerShift())
    }
}

/// The iPhone's layout (and an iPad window as narrow as one), the redesign's 1 A (2026-11-11,
/// the owner's pick): the list of sessions is home (HomeScreen), a session is pushed over it
/// (the system's back swipe from the left edge, or ‹, takes it off again) and its changes over
/// that. Search covers the list; the Inbox, the Queue and Settings open as sheets. The drawer
/// and its edge drag are gone.
struct GHome: View {
    @Environment(EdenCodeStore.self) private var store

    /// (What DrawerShift moved the screen by, a whole drawer open.)
    static let push: CGFloat = 300

    var body: some View {
        @Bindable var store = store
        ZStack {
            EdenBackground()
            NavigationStack(path: $store.path) {
                HomeScreen()
                    .navigationDestination(for: EdenCodeStore.Route.self) { route in
                        switch route {
                        case .session(let id): SessionScreen(id: id).id(id)
                        case .changes(let id): ChangesScreen(id: id)
                        }
                    }
            }
            if store.searching {
                SearchScreen()
                    .transition(.opacity)
                    .zIndex(1)
            }
            ApprovalOverlay()
                .zIndex(2)
        }
        .animation(.easeOut(duration: 0.2), value: store.searching)
        .onAppear { store.showingCompact() }
        .sheet(item: $store.panel) { panel in
            PanelSheet(panel: panel)
        }
        .sheet(item: $store.artifact) { shown in
            NavigationStack {
                ArtifactPane(shown: shown)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { store.artifact = nil } } }
            }
            .edenTextSize()
        }
    }
}

/// Puts the keyboard away, whatever has it (the input bar, a sheet's field; Gboard or Apple's).
enum Keyboard {
    @MainActor static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        for scene in UIApplication.shared.connectedScenes {
            (scene as? UIWindowScene)?.windows.forEach { $0.endEditing(true) }
        }
    }
}

/// The Inbox, the Queue or Settings, with Done; and Usage, from its button beside Settings
/// (the iPhone's).
struct PanelSheet: View {
    var panel: EdenCodeStore.Panel
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Group {
                switch panel {
                case .inbox: InboxView()
                case .queue: QueueView()
                case .settings: SettingsView()
                case .usage: UsageSheet()
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { store.panel = nil }
                }
            }
        }
        .edenTextSize()
        // "Pair another Mac" from Settings or Usage: over this sheet (RootView's can't show while it's up).
        .sheet(isPresented: $store.showPairing) {
            NavigationStack { PairingView(first: false) }.edenTextSize()
        }
    }
}

// MARK: - The mockups' glyphs (their SVG paths, 24 pt boxes unless said)

/// ☰ with uneven lines (M4 7h16 M4 12h10 M4 17h13).
struct MenuGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        for (y, end) in [(7.0, 20.0), (12.0, 14.0), (17.0, 17.0)] {
            path.move(to: p(4, y))
            path.addLine(to: p(end, y))
        }
        return path
    }
}

/// ✎: a pen over a line (M12 20h9, M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z).
struct PencilGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(12, 20))
        path.addLine(to: p(21, 20))
        path.move(to: p(16.5, 3.5))
        path.addArc(center: p(18, 5), radius: 2.1 * s, startAngle: .degrees(225), endAngle: .degrees(45), clockwise: false)
        path.addLine(to: p(7, 19))
        path.addLine(to: p(3, 20))
        path.addLine(to: p(4, 16))
        path.closeSubpath()
        return path
    }
}

/// The diff mark of "2 files changed" (a 20 pt box: a rounded square, ± inside).
struct DiffGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 20
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path(roundedRect: CGRect(origin: p(3, 3), size: CGSize(width: 14 * s, height: 14 * s)), cornerRadius: 3 * s)
        path.move(to: p(10, 6.5)); path.addLine(to: p(10, 11.5))
        path.move(to: p(7.5, 9)); path.addLine(to: p(12.5, 9))
        path.move(to: p(7.5, 14)); path.addLine(to: p(12.5, 14))
        return path
    }
}

/// The search lens (circle r7 at 11,11; a handle to 20,20).
struct SearchGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path(ellipseIn: CGRect(origin: p(4, 4), size: CGSize(width: 14 * s, height: 14 * s)))
        path.move(to: p(20, 20)); path.addLine(to: p(16, 16))
        return path
    }
}

/// Settings: a hub and eight spokes.
struct GearGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path(ellipseIn: CGRect(origin: p(9, 9), size: CGSize(width: 6 * s, height: 6 * s)))
        for (a, b) in [((12.0, 2.0), (12.0, 5.0)), ((12, 19), (12, 22)), ((2, 12), (5, 12)), ((19, 12), (22, 12)),
                       ((4.9, 4.9), (7, 7)), ((17, 17), (19.1, 19.1)), ((4.9, 19.1), (7, 17)), ((17, 7), (19.1, 4.9))] {
            path.move(to: p(a.0, a.1))
            path.addLine(to: p(b.0, b.1))
        }
        return path
    }
}

/// A 44 pt round glass control (☰, ✎).
struct GCircleButton<Glyph: Shape>: View {
    var glyph: Glyph
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            glyph
                .stroke(EdenTheme.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 20, height: 20)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(PressScale(scale: 0.94))
        .gGlass(Circle(), interactive: true)
        .accessibilityLabel(label)
    }
}
