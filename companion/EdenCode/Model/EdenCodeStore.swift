import Foundation
import Observation
import UIKit

/// The app's state: the paired Macs and the one in use, what it says (sessions, the cards that
/// wait, the pin, options, usage, the to-do column), and where the app should go next (a
/// push, a handoff, a Live Activity tapped). One per app.
///
/// Navigation: no tab bar. On the iPhone (a compact width; the redesign's 1 A, 2026-11-11) the
/// app opens on its list of sessions, and a session (then its changes) is pushed over it. The
/// iPad's full width keeps the G design's split: the sessions beside the open session (or the
/// new-session screen) and a pane. The Inbox, the Queue and Settings open as sheets.
@MainActor
@Observable
final class EdenCodeStore {
    /// What opens over the session from the drawer (Usage: from its button, on the iPhone).
    enum Panel: String, Identifiable, Hashable {
        case inbox, queue, settings, usage
        var id: String { rawValue }
    }

    /// What the iPhone pushes over its list: a session, and its changes (the receipt,
    /// keep/undo, comments).
    enum Route: Hashable {
        case session(Int)
        case changes(Int)
    }

    /// The iPad's pane beside the session, as the Mac window's: its changes, the project's
    /// files, git, and the slash commands.
    enum Pane: String, CaseIterable, Identifiable, Hashable {
        case changes, files, git, commands, terminal, artifact
        var id: String { rawValue }
        /// The panes with a button of their own (an artifact's opens from its card).
        static let buttons: [Pane] = [.changes, .files, .git, .terminal, .commands]
        var title: String {
            switch self {
            case .changes: "Changes"
            case .files: "Files"
            case .git: "Git"
            case .commands: "Commands"
            case .terminal: "Terminal"
            case .artifact: "Artifact"
            }
        }
        var symbol: String {
            switch self {
            case .changes: "plus.forwardslash.minus"
            case .files: "folder"
            case .git: "arrow.triangle.branch"
            case .commands: "command"
            case .terminal: "terminal"
            case .artifact: "sparkles.rectangle.stack"
            }
        }
    }

    private(set) var macs: [Pairing] = []
    private(set) var current: Pairing?
    private(set) var backend: (any CodeBackend)? {
        didSet { search.use(backend) }
    }
    /// "Try a demo": DemoBackend's sample data stands in for a Mac (App Review, anyone without
    /// a Mac yet, the debug screenshots). While it's on, nothing reaches the network: no push
    /// registration, no Live Activities, no relay, no widget, and its Macs are never saved.
    private(set) var demo = false

    var home = PhoneHome()
    var options = PhoneOptions()
    var usage: PhoneUsage?
    var todos = PhoneTodos(cards: [])
    /// The Mac's to-dos have come (the Queue says "No to-dos" only then, not before they do).
    private(set) var todosLoaded = false
    /// The Mac's last error, in words, for the banner; nil while things work.
    var problem: String?
    /// The page's switch is off on the Mac (403 off): what to tell the owner.
    var switchedOff = false
    var loaded = false
    /// The last request reached the Mac through Eden's relay (MacRouter), not straight (the
    /// home's Mac line says so).
    private(set) var relayed = false
    /// The Mac in use said it was going to sleep and hasn't answered since (MacSleepNotes).
    private(set) var macAsleep = false
    /// The owner asked to be told when the Mac in use is back (the wake card's bell).
    private(set) var tellWhenBack = false
    /// The demo's connection, as a screenshot or a test wants it shown (-EDENCODEMacLink).
    var demoLink: MacLink?

    /// How this iPhone reaches the Mac now, for the foot line (MacLink).
    var link: MacLink {
        if demo, let demoLink { return demoLink }
        return MacLink.from(issue: issue?.kind, switchedOff: switchedOff, loaded: loaded, relayed: relayed, asleep: macAsleep)
    }

    /// The sessions a sleeping Mac holds: the ones that were working when it was last heard.
    var pausedByAsleep: [PhoneSummary] {
        link == .asleep ? home.sessions.filter { $0.status == .working } : []
    }

    /// The session on screen (the iPhone's pushed one; the iPad's middle column, where nil
    /// shows the new-session screen).
    var openSession: Int?
    /// The iPhone's stack over its list: what's open there. A pop (the back button, the edge
    /// swipe) closes the session. The iPad's split doesn't use it.
    var path: [Route] = [] {
        didSet {
            if !split { openSession = Self.session(in: path) }
            // (The full-screen terminal's session left the stack: the terminal goes with it.)
            if !split, let shown = phoneTerminal, !path.contains(.session(shown)) { phoneTerminal = nil }
        }
    }
    /// True on an iPad's full width (a regular size class): the sessions stay in a sidebar,
    /// the session in the middle, and a pane beside it, as on the Mac. The list as home, the
    /// back button and the pushed Changes page are the iPhone's.
    var split = false {
        // (The iPhone's full-screen terminal belonged to its pushed session, gone with the
        // compact layout: it doesn't come back by itself later.)
        didSet { if split && phoneTerminal != nil { phoneTerminal = nil } }
    }
    /// Whether the app opens on a session: the iPad's split, which always shows one. The
    /// iPhone opens on its list, what needs the owner first (1 A), never on a session by itself.
    var landsOnSession = UIDevice.current.userInterfaceIdiom == .pad
    /// The iPhone's search, over its list (the home lane's part 2 builds the screen out). Put
    /// away, whatever put it away, its ask on the way to the Mac stops (SessionSearch.leave).
    var searching = false {
        didSet {
            guard searching != oldValue else { return }
            if searching { search.resume() } else { search.leave() }
        }
    }
    /// The search opened by the mic in its field: it listens at once.
    var searchListens = false
    /// Asks the home's new-session bar to take the keyboard (✎ in a session: 9 B has no
    /// new-session screen of its own). A count, so each ask is new.
    var newTaskFocus = 0
    /// A session just started from the home's bar: its row is lit for a moment.
    var freshSession: Int?
    /// What the home's new-session bar starts: the project, the copy, the model, its effort.
    let newTask = NewTask()
    /// Sessions archived from this iPhone: off its list even where the Mac's list doesn't say
    /// (a Mac from before the archive route takes the window's own command instead).
    @ObservationIgnored private var archivedHere: Set<Int> = []
    /// The iPad's pane beside the session (nil: none).
    var pane: Pane?
    /// The iPad's pane choices now: the fixed ones, and the artifact's once one is open.
    var panes: [Pane] { Pane.buttons + (artifact == nil ? [] : [.artifact]) }

    /// The artifact on show (its pane on the iPad, a sheet on the iPhone).
    var artifact: ShownArtifact?
    /// Sessions whose terminal Face ID unlocked (once per session, until the app quits).
    var terminalUnlocked: Set<Int> = []
    /// The iPhone's terminal, full screen over this session (its title's menu › Terminal).
    var phoneTerminal: Int?
    /// The iPad shows the Mac's own Eden Code window (MacWindowView), or its own layout
    /// (IPadHome) when the owner chose that or the Mac can't serve it. Kept on this device.
    var useMacWindow: Bool = UserDefaults.standard.object(forKey: "edencode.macWindow") as? Bool ?? true {
        didSet { UserDefaults.standard.set(useMacWindow, forKey: "edencode.macWindow") }
    }
    /// Settings › Text size: steps from the device's own text size (0, the default, is the
    /// device's). Kept on this device; RootView draws the whole app at it (EdenType, R3-85).
    var textSteps: Int = UserDefaults.standard.integer(forKey: EdenType.stepsKey) {
        didSet { UserDefaults.standard.set(textSteps, forKey: EdenType.stepsKey) }
    }
    /// Face ID said yes to the window this time the app is open.
    var windowUnlocked = false
    /// The iPad's Mac window (MacWindowView) is on screen. It has everything live over its own
    /// connection, so the 5 s home poll stands down while it shows (a slow one keeps the Live
    /// Activities and the badge right) and comes back at once when it goes.
    var macWindowVisible = false {
        didSet {
            if oldValue && !macWindowVisible && polling != nil { startPolling() }
        }
    }

    struct ShownArtifact: Identifiable, Equatable {
        var session: Int
        var aid: String
        var version: Int
        var id: String { "\(aid)#\(version)" }
    }
    /// The Inbox, the Queue or Settings, over everything.
    var panel: Panel?
    /// A card with no session to show it in (a session's own cards show inside it, G4).
    var sheetCard: PhoneCard?
    /// True once the app has chosen what to show first (or the owner chose): the landing
    /// session is picked once, never over the owner's own choice.
    private(set) var landed = false
    var showPairing = false
    /// A pairing QR code opened from outside (the Camera app, edencode://pair?…), for the
    /// pairing screen to pair with; or why it couldn't be read.
    var pendingPair: PairPayload?
    var pendingPairProblem: String?
    /// The drawer's search (the Mac's ⌘K search, or the titles here when it can't answer).
    let search = SessionSearch()

    /// What's typed in each input bar ("session:5", "newtask", "new"), kept here rather than in
    /// the screen: RootView builds every screen again when the text size changes, and the
    /// words stayed. Forgotten with the Mac.
    @ObservationIgnored private var drafts: [String: ComposerDraft] = [:]
    /// The pairing screen's typed address and code, kept the same way.
    @ObservationIgnored let pairingDraft = PairingDraft()

    func draft(_ key: String) -> ComposerDraft {
        if let kept = drafts[key] { return kept }
        let made = ComposerDraft()
        drafts[key] = made
        return made
    }

    /// Settings, kept on this iPhone.
    var speakReplies: Bool {
        didSet { UserDefaults.standard.set(speakReplies, forKey: "edencode.speakReplies") }
    }
    var liveActivitiesOn: Bool {
        didSet { UserDefaults.standard.set(liveActivitiesOn, forKey: "edencode.liveActivities") }
    }

    private var polling: Task<Void, Never>?
    /// The sessions opened lately, with what each holds (SessionModel), so opening one again
    /// carries on from where it was instead of loading it again. The last few only (newest
    /// last); forgotten when the Mac in use (or the demo) changes.
    @ObservationIgnored private var sessionModels: [Int: SessionModel] = [:]
    @ObservationIgnored private var sessionOrder: [Int] = []
    static let sessionsKept = 8
    /// The Live Activities kept in step with the list (EdenLiveActivities.sync), off the
    /// refresh: the sync asks the Mac for each live session's state (up to 10 s over the
    /// relay), and the list, a new task's lit row, Archive, Stop and a Lock Screen answer all
    /// waited for it. One at a time: a refresh while one runs leaves its list for one more.
    @ObservationIgnored private var liveSyncing: Task<Void, Never>?
    @ObservationIgnored private var liveSyncNext: [PhoneSummary]?
    /// What the sync does (the tests put their own).
    @ObservationIgnored var syncLive: @MainActor (EdenCodeStore, [PhoneSummary]) async -> Void = { store, sessions in
        await EdenLiveActivities.shared.sync(sessions, enabled: store.liveActivitiesOn, api: store.current?.api, backend: store.backend)
    }
    private var lastPinOpened: Double {
        get { UserDefaults.standard.double(forKey: "edencode.lastPin") }
        set { UserDefaults.standard.set(newValue, forKey: "edencode.lastPin") }
    }

    init() {
        speakReplies = UserDefaults.standard.object(forKey: "edencode.speakReplies") as? Bool ?? false
        liveActivitiesOn = UserDefaults.standard.object(forKey: "edencode.liveActivities") as? Bool ?? true
        #if DEBUG
        if EdenDebug.fixtures {
            startDemo()
            return
        }
        #endif
        macs = loadMacs()
        select(MacStore.current(in: macs))
        // Removed Macs that hadn't heard yet that this iPhone is gone: told again now.
        unregisterWaiting = !MacStore.unregistering.isEmpty
        if unregisterWaiting { Task { await unregisterRemoved() } }
    }

    /// The paired Macs, from the Keychain. One that can't be read now (woken before the first
    /// unlock after a restart) is not "no Macs": it's read again before any change is saved
    /// over it (macsUnread).
    private func loadMacs() -> [Pairing] {
        if let found = MacStore.loadChecked() {
            macsUnread = false
            return found
        }
        macsUnread = true
        return []
    }

    /// The Keychain couldn't be read the last time: what's in `macs` isn't the list.
    @ObservationIgnored private(set) var macsUnread = false

    /// Read again when the last read failed (the app comes to the front, a pairing, a removal).
    func reloadMacsIfUnread() {
        guard macsUnread, let found = MacStore.loadChecked() else { return }
        macsUnread = false
        macs = found
        if current == nil, let first = MacStore.current(in: found) { select(first) }
    }

    /// The connection's problem as the banner shows it (what happened, what to do, a button).
    var issue: EdenCodeProblem?

    // MARK: - Macs

    var paired: Bool { backend != nil }

    func select(_ pairing: Pairing?) {
        if demo {
            // The demo's Macs are only labels: switching between them never makes a connection.
            if let pairing, DemoBackend.macs.contains(where: { PairingStore.same($0, pairing) }) {
                if current.map({ !PairingStore.same($0, pairing) }) ?? true {
                    terminalUnlocked = []
                    phoneTerminal = nil
                }
                current = pairing
                return
            }
            demo = false
            macs = loadMacs()
        }
        current = pairing
        MacStore.currentID = pairing.map(MacStore.key)
        // A terminal Face ID unlocked was that Mac's: another Mac's session 5 is another shell,
        // and asks again. Its full-screen terminal goes too.
        terminalUnlocked = []
        phoneTerminal = nil
        dropHomesAsked()
        forgetSessions()
        drafts = [:]
        archivedHere = []
        backend = pairing.map { LiveBackend(api: $0.api) }
        // The relay (askeden.com, when signed in to the Eden account on this iPhone) is for
        // the Mac in use.
        MacRouter.pairingSource = { [pairing] in pairing }
        let routed = Task { await MacRouter.shared.reload() }
        // The iPad's Mac window was the Mac before's: closed, and what its page kept with it.
        MacWindowHolder.shared.forget()
        home = PhoneHome()
        options = PhoneOptions()
        usage = nil
        usageProblem = nil
        todos = PhoneTodos(cards: [])
        todosLoaded = false
        loaded = false
        problem = nil
        issue = nil
        switchedOff = false
        relayed = false
        macAsleep = MacSleepNotes.asleep(pairing?.fingerprint)
        tellWhenBack = MacSleepNotes.wantsTold(pairing?.fingerprint)
        path = []
        openSession = nil
        landed = false
        // (once the router knows this Mac, so the first call already goes the right way)
        if pairing != nil { Task { await routed.value; await refreshAll() } }
    }

    func added(_ pairing: Pairing) {
        if demo { endDemo() }
        pairingDraft.address = ""
        pairingDraft.code = ""
        reloadMacsIfUnread()
        macs = MacStore.adding(pairing, to: macs)
        if !macsUnread { MacStore.save(macs) }  // (never over a list that couldn't be read)
        LockScreen.keepKeys()
        select(pairing)
        // Notifications are asked for here, once a real Mac is paired and can send them
        // (never at first launch, and never for the demo).
        PushRegistrar.shared.requestPermissionIfNeeded()
        PushRegistrar.shared.registerAgain()
    }

    func remove(_ pairing: Pairing) {
        if demo { endDemo(); return }
        reloadMacsIfUnread()
        // Told until it hears (a Mac asleep now is told on a later launch): until then it
        // would keep sending this iPhone its notifications.
        MacStore.unregistering = MacStore.adding(pairing, to: MacStore.unregistering)
        unregisterWaiting = true
        pushPending.remove(MacStore.key(pairing))
        Task { await unregisterRemoved() }
        macs = MacStore.removing(pairing, from: macs)
        if !macsUnread { MacStore.save(macs) }
        LockScreen.keepKeys()
        if current.map({ PairingStore.same($0, pairing) }) ?? false { select(macs.first) }
    }

    /// The push token for every paired Mac (each sends this app's pushes on its own). A Mac
    /// that doesn't take it now (asleep, away) is asked again on the next refresh that reaches
    /// a Mac, until it does (pushPending).
    func registerPush(token: String) async {
        if demo { return }
        pushToken = token
        pushPending = Set(macs.filter(\.isPinned).map(MacStore.key))
        await registerPending()
    }

    /// The Macs still to take the push token (by MacStore.key).
    @ObservationIgnored private(set) var pushPending: Set<String> = []
    @ObservationIgnored private var pushToken: String?
    @ObservationIgnored private var pushRegistering = false
    /// How the token goes to a Mac, and how a removed Mac is told (the tests put their own).
    @ObservationIgnored var pushRegister: (JarvisAPI, String) async throws -> Void = { api, token in
        let bundle = Bundle.main.bundleIdentifier ?? "com.askeden.jarvis.edencode"
        try await api.registerPush(token: token, environment: PushEnvironment.current, bundleID: bundle)  // (sandbox or production, as the Mac names them)
    }
    @ObservationIgnored var pushUnregister: (JarvisAPI) async throws -> Void = { try await $0.unregisterPush() }

    /// The token to every Mac that hasn't taken it yet; one at a time.
    func registerPending() async {
        guard !demo, let token = pushToken, !pushPending.isEmpty, !pushRegistering else { return }
        pushRegistering = true
        defer { pushRegistering = false }
        for mac in macs where pushPending.contains(MacStore.key(mac)) {
            do {
                try await pushRegister(mac.api, token)
                pushPending.remove(MacStore.key(mac))
            } catch {
                // (kept: asked again on a later refresh)
            }
        }
        // (Macs no longer paired aren't waited on.)
        pushPending.formIntersection(macs.map(MacStore.key))
    }

    @ObservationIgnored private var unregisteringNow = false
    /// Some removed Mac hasn't heard yet (kept here: the 5 s poll doesn't read the Keychain).
    @ObservationIgnored private var unregisterWaiting = false

    /// Tells each removed Mac this iPhone is gone, until it hears (MacStore.unregistering).
    func unregisterRemoved() async {
        guard !unregisteringNow else { return }
        unregisteringNow = true
        defer { unregisteringNow = false }
        for pairing in MacStore.unregistering {
            // (Paired again since: it keeps this iPhone.)
            if macs.contains(where: { PairingStore.same($0, pairing) }) {
                MacStore.unregistering = MacStore.removing(pairing, from: MacStore.unregistering)
                continue
            }
            do {
                try await pushUnregister(pairing.api)
                MacStore.unregistering = MacStore.removing(pairing, from: MacStore.unregistering)
            } catch {
                // (kept: told again on a later refresh or launch)
            }
        }
        unregisterWaiting = !MacStore.unregistering.isEmpty
    }

    // MARK: - Reading

    func refreshAll() async {
        await refreshHome()
        async let options = try? backend?.options()
        async let usage = try? backend?.usage()
        async let todos = try? backend?.todos()
        // (Each only when it changes: setting an @Observable property tells every view that
        // reads it, even to the same value; the iPad's input bar reads the options.)
        if let found = await options, found != self.options { self.options = found }
        if let found = await usage { took(found) }
        let found = await todos
        if let found, found != self.todos { self.todos = found }
        // (Asked: a Mac without to-dos, or one that didn't answer, is "No to-dos" as before.)
        if backend != nil && !todosLoaded { todosLoaded = true }
    }

    /// The home's asks, numbered: an answer older than one already shown (the 5 s poll's,
    /// landing after an Allow's own refresh), or asked of the Mac before (select), is dropped.
    @ObservationIgnored private var homeAsked = 0
    @ObservationIgnored private var homeShown = 0

    func refreshHome() async {
        guard let backend else { return }
        homeAsked += 1
        let ask = homeAsked
        // (Still the newest, and still the Mac it was asked of, once it's back.)
        func stillNewest() -> Bool {
            guard ask > homeShown else { return false }
            homeShown = ask
            return true
        }
        do {
            var found = try await backend.home()
            guard stillNewest() else { return }
            if !archivedHere.isEmpty {
                for index in found.sessions.indices where archivedHere.contains(found.sessions[index].id) {
                    found.sessions[index].archived = true
                }
            }
            // (Each only when it changes: a poll every 5 s mostly brings the same, and setting
            // an @Observable property tells every view that reads it even when it's the same:
            // the list, the session's back button, the Mac line, the bar and the session screen,
            // which reads the cards waiting, drew each time.)
            if home != found { home = found }
            if !loaded { loaded = true }
            land()
            if problem != nil { problem = nil }
            if issue != nil { issue = nil }
            if switchedOff { switchedOff = false }
            openPinIfNew(found.pinned)
            if demo {
                // (The demo's Mac is a sample one "through the relay", as the mockups show it.)
                if !relayed { relayed = true }
                #if DEBUG
                if EdenDebug.liveDemo != nil { await LockScreenDemo.show(backend: backend) }
                #endif
                return
            }
            let era = macEra
            await answered()
            guard era == macEra else { return }
            // A Mac answers: whatever push registration didn't go before is tried again.
            if !pushPending.isEmpty || unregisterWaiting {
                Task { await registerPending(); await unregisterRemoved() }
            }
            syncLiveActivities(found.sessions)
            WidgetSnapshotStore.save(home: found, mac: current?.macLabel ?? "")
            badge(found.needsYouCount)
        } catch {
            guard stillNewest() else { return }
            loaded = true
            note(error)
        }
    }

    /// Whatever home answers are on the way are another Mac's (or the demo's): dropped.
    private func dropHomesAsked() {
        homeShown = homeAsked
        macEra += 1
    }

    /// Counts the Macs (and demos) in use since launch: work that awaited across a change stops.
    @ObservationIgnored private var macEra = 0

    /// The Live Activities for this list, without the refresh waiting (liveSyncing).
    private func syncLiveActivities(_ sessions: [PhoneSummary]) {
        liveSyncNext = sessions
        guard liveSyncing == nil else { return }
        liveSyncing = Task { [weak self] in
            while let self, let sessions = self.liveSyncNext {
                self.liveSyncNext = nil
                await self.syncLive(self, sessions)
            }
            self?.liveSyncing = nil
        }
    }

    /// The icon's badge, only when its count changes, and without the list waiting for it:
    /// iOS can take seconds to set it (28 s for the simulator's first), and every refresh, an
    /// archive, a stop and a new task's row waited that long.
    /// One write at a time, the newest count last; the count is kept as set only once iOS
    /// took it, so one that failed is written again on the next refresh.
    private func badge(_ count: Int) {
        badgeWanted = count
        guard badging == nil, count != badgeCount else { return }
        badging = Task { [weak self] in
            while let self, let want = self.badgeWanted, want != self.badgeCount {
                do {
                    try await self.setBadge(want)
                    self.badgeCount = want
                } catch {
                    self.badgeWanted = nil
                    break
                }
            }
            self?.badging = nil
        }
    }

    /// The count on the icon (nil: not set since launch), the one to set, and the write.
    @ObservationIgnored private var badgeCount: Int?
    @ObservationIgnored private var badgeWanted: Int?
    @ObservationIgnored private var badging: Task<Void, Never>?
    /// How the badge is set (the tests put their own).
    @ObservationIgnored var setBadge: @MainActor (Int) async throws -> Void = { try await UNBadge.set($0) }

    func refreshTodos() async {
        guard let backend else { return }
        if let found = try? await backend.todos() { todos = found }
        if !todosLoaded { todosLoaded = true }
    }

    func refreshUsage() async {
        guard let backend else { return }
        do {
            took(try await backend.usage())
            if usageProblem != nil { usageProblem = nil }
        } catch {
            // (Said on the Usage page, which otherwise said "Asking your Mac…" for good.)
            let said = EdenCodeProblem.describe(error)
            if usageProblem != said { usageProblem = said }
        }
    }

    /// Why today's usage didn't come, the last time it was asked for (nil: it came).
    private(set) var usageProblem: String?

    /// A usage answer: kept only when it says something new (the home's button and the Usage
    /// page redraw only then).
    private func took(_ found: PhoneUsage) {
        if usage != found { usage = found }
    }

    /// How often the iPhone's Usage button (today's cost, or a limit past 80 %) asks again.
    static let usageEvery = 60

    /// Every 5 s while the app is in front (docs/eden-code-phone.md), and at once on a push.
    /// Behind the iPad's Mac window, once a minute (macWindowVisible). On the iPhone, the usage
    /// once a minute too, for the home's Usage button.
    func startPolling() {
        polling?.cancel()
        polling = Task { [weak self] in
            var waited = 0
            var sinceUsage = 0
            while !Task.isCancelled {
                guard let self else { return }
                if !self.macWindowVisible || waited >= 60 {
                    await self.refreshHome()
                    waited = 0
                }
                if !self.split && !self.demo && self.issue == nil && sinceUsage >= Self.usageEvery {
                    await self.refreshUsage()
                    sinceUsage = 0
                }
                try? await Task.sleep(for: .seconds(5))
                waited += 5
                sinceUsage += 5
            }
        }
    }

    // MARK: - The Mac's sleep (MacLink, MacSleepNotes)

    /// The Mac answered: it isn't asleep (whatever it said before), and the way it was reached
    /// (straight or through the relay) is the line's to say.
    private func answered() async {
        let relaying = await MacRouter.shared.isRelaying
        if relayed != relaying { relayed = relaying }
        if macAsleep { woke(current?.fingerprint) }
    }

    /// A Mac's push about its sleep (Around's remote notification): it's going to sleep, or it
    /// woke. Kept for that Mac; the line and the wake card change when it's the one in use.
    func heard(sleepNotice userInfo: [AnyHashable: Any]) {
        guard !demo, let notice = MacSleepNotes.notice(userInfo) else { return }
        let pin = CertificatePin.normalize(notice.fingerprint)
        let ours = pin != nil && current?.fingerprint.flatMap(CertificatePin.normalize) == pin
        if notice.asleep {
            MacSleepNotes.set(notice.fingerprint, asleep: true)
            if ours { macAsleep = true }
        } else {
            woke(notice.fingerprint, ours: ours)
            if ours { Task { await refreshAll() } }
        }
    }

    /// The Mac is back: told to the owner when they asked (the wake card's bell).
    private func woke(_ fingerprint: String?, ours: Bool = true) {
        MacSleepNotes.set(fingerprint, asleep: false)
        if ours { macAsleep = false }
        guard MacSleepNotes.wantsTold(fingerprint) else { return }
        MacSleepNotes.tell(fingerprint, false)
        if ours { tellWhenBack = false }
        let pin = fingerprint.flatMap(CertificatePin.normalize)
        let name = macs.first { $0.fingerprint.flatMap(CertificatePin.normalize) == pin }?.macLabel ?? "Your Mac"
        WakeAlert.post(mac: name)
    }

    /// "Tell me when it's back": a notification when the Mac in use wakes (its push says so;
    /// with the app open, the line turns green too). Asks for notifications first if need be.
    func askToBeToldWhenBack() {
        if demo {
            tellWhenBack = true
            return
        }
        guard let fingerprint = current?.fingerprint else { return }
        MacSleepNotes.tell(fingerprint, true)
        tellWhenBack = true
        PushRegistrar.shared.requestPermissionIfNeeded()
    }

    func stopPolling() {
        polling?.cancel()
        polling = nil
    }

    // MARK: - Sessions on screen

    /// The session's model: the one kept from the last time it was open (it resumes its long
    /// poll from there, fetching only what's new), else a new one. nil with no Mac.
    func sessionModel(_ id: Int) -> SessionModel? {
        guard let backend else { return nil }
        sessionOrder.removeAll { $0 == id }
        sessionOrder.append(id)
        if let kept = sessionModels[id] { return kept }
        let made = SessionModel(id: id, backend: backend)
        sessionModels[id] = made
        while sessionOrder.count > Self.sessionsKept {
            sessionModels.removeValue(forKey: sessionOrder.removeFirst())?.forget()
        }
        return made
    }

    private func forgetSessions() {
        for model in sessionModels.values { model.forget() }
        sessionModels = [:]
        sessionOrder = []
    }

    func note(_ error: Error) {
        guard let found = EdenCodeProblem(error, online: NetworkWatch.shared.online) else { return }
        switchedOff = found.kind == .switchedOff
        issue = found
        problem = found.text
    }

    /// The banner's button: try again now, or pair again when the Mac forgot this iPhone.
    func recover() {
        switch issue?.action {
        case .pairAgain: showPairing = true
        default: Task { await refreshAll() }
        }
    }

    // MARK: - Where to go

    /// The handoff's pin, when it's newer than the last one opened: opens once, as the page does.
    private func openPinIfNew(_ pinned: PhoneHome.Pinned?) {
        guard let pinned, pinned.at > lastPinOpened else { return }
        lastPinOpened = pinned.at
        open(session: pinned.id)
    }

    /// The first screen on the iPad: the session that needs the owner, else the newest; the
    /// new-session screen when there are none. Once only, and never over a session the owner
    /// opened. (The iPhone opens on its list: landsOnSession.)
    func land() {
        guard !landed else { return }
        landed = true
        guard landsOnSession else { return }
        if openSession == nil, let id = home.landingID { openSession = id }
    }

    /// The session a stack shows: its last session, or the one whose changes are on top.
    static func session(in path: [Route]) -> Int? {
        for route in path.reversed() {
            switch route {
            case .session(let id), .changes(let id): return id
            }
        }
        return nil
    }

    func open(session id: Int) {
        landed = true
        panel = nil
        searching = false
        // Another session's full-screen terminal goes with its screen (a notification, a link):
        // opening that session later doesn't open its shell by itself.
        if phoneTerminal != nil && phoneTerminal != id { phoneTerminal = nil }
        if split {
            openSession = id
            path = []
        } else {
            path = [.session(id)]
        }
    }

    func openChanges(_ id: Int) {
        open(session: id)
        if split { pane = .changes } else { path = [.session(id), .changes(id)] }
    }

    /// The iPhone's list (the back button, a link to it).
    func goHome() {
        landed = true
        searching = false
        phoneTerminal = nil
        path = []
    }

    /// The iPhone's layout came on screen (a compact width): its stack says what's open. An
    /// iPad narrowed into it keeps the session it had open, pushed over the list.
    func showingCompact() {
        if path.isEmpty, let id = openSession {
            path = [.session(id)]
        } else {
            openSession = Self.session(in: path)
        }
    }

    /// The search over the iPhone's list; listening at once when its mic was tapped.
    func openSearch(listening: Bool = false) {
        searchListens = listening
        searching = true
    }

    /// An artifact's card tapped: its pane beside the session on the iPad, a sheet on the iPhone.
    func openArtifact(_ art: PhoneEntry.Artifact, session: Int) {
        artifact = ShownArtifact(session: session, aid: art.aid, version: art.version)
        if split { pane = .artifact }
    }

    /// "See the changes": the pane beside it on the iPad, the pushed page on the iPhone.
    func showChanges(_ id: Int) {
        if split { pane = .changes } else { path.append(.changes(id)) }
    }

    /// A pane beside the session on the iPad: opens it, or shuts it when it's the one open.
    func toggle(_ pane: Pane) {
        self.pane = self.pane == pane ? nil : pane
    }

    /// ✎: a new session. The iPad's new-session screen; on the iPhone, its list with the
    /// new-session bar ready to type in (9 B: there is no screen of its own).
    func startNew() {
        landed = true
        panel = nil
        searching = false
        if split {
            openSession = nil
            path = []
        } else {
            path = []
            newTaskFocus += 1
        }
    }

    /// The Inbox, the Queue or Settings.
    func show(_ panel: Panel) {
        searching = false
        self.panel = panel
    }

    /// A card from the Inbox or a push: inside its session (G4), or on its own when it has none.
    func show(card: PhoneCard) {
        if let id = card.taskID {
            open(session: id)
        } else {
            panel = nil
            // (The search is modal for VoiceOver: a card over it couldn't be reached.)
            searching = false
            sheetCard = card
        }
    }

    /// A notification tapped: a handoff or a finished/failed session opens its session; a card
    /// opens its sheet once the home view has it.
    func open(push userInfo: [AnyHashable: Any]) {
        guard let push = JarvisPush(userInfo: userInfo) else { return }
        let jarvis = (userInfo["eden_code"] ?? userInfo["jarvis"]) as? [String: Any] ?? [:]
        let handoff = jarvis["handoff"] as? Bool ?? false
        Task {
            await refreshHome()
            switch push.kind {
            case .codeApproval, .codeNeedsYou:
                if let card = home.attention.first(where: { $0.id == push.id || $0.taskID == push.taskID }) {
                    show(card: card)
                } else if let id = push.taskID {
                    open(session: id)
                }
            default:
                if let id = push.taskID { open(session: id) }
                if handoff, let pinned = home.pinned { lastPinOpened = max(lastPinOpened, pinned.at) }
            }
        }
    }

    /// The Mac's pairing QR code, scanned with the Camera app: the pairing screen (the first
    /// screen when no Mac is paired yet, else its sheet) pairs with it.
    func openPairing(_ url: URL) {
        switch PairPayload.parse(url) {
        case .success(let payload):
            pendingPair = payload
            pendingPairProblem = nil
        case .failure(let problem):
            pendingPair = nil
            pendingPairProblem = PairPayload.message(problem)
        }
        if paired { showPairing = true }
    }

    /// edencode://session/5, edencode://changes/5, edencode://inbox, edencode://queue,
    /// edencode://settings, edencode://new, edencode://pair?… (openPairing); anything else
    /// opens the list of sessions.
    func open(url: URL) {
        guard url.scheme?.lowercased() == "edencode" else {
            if let destination = Destination(url: url), case .codeSession(let id) = destination { open(session: id) }
            return
        }
        let parts = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).filter { !$0.isEmpty }
        switch parts.first {
        case "pair": openPairing(url)
        case "session": if let id = parts.dropFirst().first.flatMap({ Int($0) }) { open(session: id) }
        case "changes": if let id = parts.dropFirst().first.flatMap({ Int($0) }) { openChanges(id) }
        case "inbox": show(.inbox)
        case "queue": show(.queue)
        case "settings": show(.settings)
        case "usage": show(.usage)
        case "new": startNew()
        default: panel = nil; goHome()
        }
    }

    // MARK: - Doing

    /// Answers a card (Face ID first for a risky yes, as the Mac asks Touch ID). False when
    /// the owner didn't confirm or the Mac didn't take it. reason: what Face ID says where it
    /// asks (an "always" says its scope: "Don't ask again for wrangler d1 commands in askeden").
    @discardableResult
    func answer(_ card: PhoneCard, _ choice: ApprovalChoice, feedback: String? = nil, reason: String? = nil) async -> Bool {
        if card.macOnly && !choice.isNegative && choice.id != card.noChoice.id { return false }
        if card.needsFaceID(choice) {
            #if DEBUG
            let skip = EdenDebug.skipUnlock  // (UI tests: the simulator's passcode isn't ours)
            #else
            let skip = false
            #endif
            if !skip {
                guard await OwnerCheck.confirm(reason ?? "Allow this on your Mac") else { return false }
            }
        }
        do {
            let ok = try await backend?.answer(card: card.id, choice: choice.id, feedback: feedback)
            await refreshHome()
            return ok?.ok ?? false
        } catch {
            note(error)
            return false
        }
    }

    /// A row swiped left: Stop (its turn ends, as Stop in the session).
    func stop(session id: Int) async {
        do {
            _ = try await backend?.stop(id: id)
        } catch {
            note(error)
        }
        await refreshHome()
    }

    /// A row swiped left: Archive. It leaves the list at once, and comes back (with why) if the
    /// Mac didn't take it.
    @discardableResult
    func archive(session id: Int) async -> Bool {
        guard let index = home.sessions.firstIndex(where: { $0.id == id }) else { return false }
        home.sessions[index].archived = true
        archivedHere.insert(id)
        var ok = false
        do {
            ok = try await backend?.archive(id: id, archived: true).ok ?? false
            if !ok { problem = "Your Mac didn’t archive it. Try again on your Mac." }
        } catch {
            note(error)
        }
        if !ok {
            archivedHere.remove(id)
            if let back = home.sessions.firstIndex(where: { $0.id == id }) { home.sessions[back].archived = false }
            return false
        }
        await refreshHome()
        return true
    }

    func startTodo(_ card: PhoneTodoCard) async -> String? {
        do {
            let ok = try await backend?.startTodo(card: card.id)
            await refreshTodos()
            if let id = ok?.id { open(session: id) }
            return nil
        } catch {
            return EdenCodeProblem.describe(error)
        }
    }

    // MARK: - The demo

    /// "Try a demo": sample sessions, cards and changes instead of a Mac. Nothing is saved and
    /// nothing is sent anywhere (DemoBackend); Exit demo or pairing a real Mac ends it.
    func startDemo() {
        let fixture = DemoBackend.shared
        fixture.reset()
        demo = true
        macs = DemoBackend.macs
        current = macs.first
        terminalUnlocked = []
        phoneTerminal = nil
        dropHomesAsked()
        forgetSessions()
        drafts = [:]
        backend = fixture
        MacRouter.pairingSource = { nil }
        home = fixture.homeNow
        options = fixture.optionsNow
        usage = fixture.usageNow
        usageProblem = nil
        todos = fixture.todosNow
        todosLoaded = true
        problem = nil
        issue = nil
        switchedOff = false
        macAsleep = false
        tellWhenBack = false
        #if DEBUG
        demoLink = EdenDebug.macLink  // (-EDENCODEMacLink direct|relay|asleep: the foot line's other states)
        #endif
        loaded = true
        relayed = true  // (its sample Mac answers "through the relay", as the mockups show it)
        path = []
        openSession = nil
        panel = nil
        searching = false
        archivedHere = []
        landed = false
        land()
    }

    #if DEBUG
    /// For tests: a backend of their own in place of a Mac (nothing saved, nothing sent).
    func use(testBackend: any CodeBackend) {
        dropHomesAsked()
        backend = testBackend
        loaded = true
    }

    /// For tests: these Macs as the paired ones (nothing saved).
    func use(testMacs: [Pairing]) {
        macs = testMacs
        macsUnread = false
    }
    #endif

    /// Back to the pairing screen (or the Macs this iPhone really is paired with).
    func endDemo() {
        demo = false
        panel = nil
        searching = false
        sheetCard = nil
        macs = loadMacs()
        select(MacStore.current(in: macs))
    }
}

/// The pairing screen's typed fields (EdenCodeStore.pairingDraft).
@MainActor
@Observable
final class PairingDraft {
    var address = ""
    var code = ""
}

/// The app icon's badge: what waits on the owner.
enum UNBadge {
    @MainActor static func set(_ count: Int) async throws {
        try await UNUserNotificationCenter.current().setBadgeCount(count)
    }
}

import UserNotifications
