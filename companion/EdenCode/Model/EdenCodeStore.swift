import Foundation
import Observation
import UIKit

/// The app's state: the paired Macs and the one in use, what it says (sessions, the cards that
/// wait, the pin, options, usage, the to-do column), and where the app should go next (a
/// push, a handoff, a Live Activity tapped). One per app.
///
/// Navigation is the G design's (2026-10-16): no tab bar. One session fills the screen (or the
/// new-session screen when none is open); the drawer from the left lists every session; the
/// Inbox, the Queue and Settings open over it as sheets from the drawer.
@MainActor
@Observable
final class EdenCodeStore {
    /// What opens over the session from the drawer (Usage: from its button, on the iPhone).
    enum Panel: String, Identifiable, Hashable {
        case inbox, queue, settings, usage
        var id: String { rawValue }
    }

    /// What pushes onto the session: its changes (the receipt, keep/undo, comments).
    enum Route: Hashable {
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
    /// The Mac's last error, in words, for the banner; nil while things work.
    var problem: String?
    /// The page's switch is off on the Mac (403 off): what to tell the owner.
    var switchedOff = false
    var loaded = false
    /// The last request reached the Mac through Eden's relay (MacRouter), not straight.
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

    /// The session on screen; nil shows the new-session screen (G3).
    var openSession: Int?
    var path: [Route] = []
    /// The sessions drawer (G2).
    var drawerOpen = false
    /// True on an iPad's full width (a regular size class): the sessions stay in a sidebar,
    /// the session in the middle, and a pane beside it, as on the Mac. The drawer, ☰ and the
    /// pushed Changes page are the iPhone's.
    var split = false
    /// The iPad's pane beside the session (nil: none).
    var pane: Pane?
    /// The iPad's pane choices now: the fixed ones, and the artifact's once one is open.
    var panes: [Pane] { Pane.buttons + (artifact == nil ? [] : [.artifact]) }

    /// The artifact on show (its pane on the iPad, a sheet on the iPhone).
    var artifact: ShownArtifact?
    /// Sessions whose terminal Face ID unlocked (once per session, until the app quits).
    var terminalUnlocked: Set<Int> = []
    /// The iPad shows the Mac's own Eden Code window (MacWindowView), or its own layout
    /// (IPadHome) when the owner chose that or the Mac can't serve it. Kept on this device.
    var useMacWindow: Bool = UserDefaults.standard.object(forKey: "edencode.macWindow") as? Bool ?? true {
        didSet { UserDefaults.standard.set(useMacWindow, forKey: "edencode.macWindow") }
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
    private let liveActivities = EdenLiveActivities()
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
        macs = MacStore.load()
        select(MacStore.current(in: macs))
    }

    /// The connection's problem as the banner shows it (what happened, what to do, a button).
    var issue: EdenCodeProblem?

    // MARK: - Macs

    var paired: Bool { backend != nil }

    func select(_ pairing: Pairing?) {
        if demo {
            // The demo's Macs are only labels: switching between them never makes a connection.
            if let pairing, DemoBackend.macs.contains(where: { PairingStore.same($0, pairing) }) {
                current = pairing
                return
            }
            demo = false
            macs = MacStore.load()
        }
        current = pairing
        MacStore.currentID = pairing.map(MacStore.key)
        forgetSessions()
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
        todos = PhoneTodos(cards: [])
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
        macs = MacStore.adding(pairing, to: macs)
        MacStore.save(macs)
        select(pairing)
        // Notifications are asked for here, once a real Mac is paired and can send them
        // (never at first launch, and never for the demo).
        PushRegistrar.shared.requestPermissionIfNeeded()
        PushRegistrar.shared.registerAgain()
    }

    func remove(_ pairing: Pairing) {
        if demo { endDemo(); return }
        let api = pairing.api
        Task { try? await api.unregisterPush() }
        macs = MacStore.removing(pairing, from: macs)
        MacStore.save(macs)
        if current.map({ PairingStore.same($0, pairing) }) ?? false { select(macs.first) }
    }

    /// The push token for every paired Mac (each sends this app's pushes on its own).
    func registerPush(token: String) async {
        if demo { return }
        let bundle = Bundle.main.bundleIdentifier ?? "com.askeden.jarvis.edencode"
        #if DEBUG
        let environment = "development"
        #else
        let environment = "production"
        #endif
        for mac in macs where mac.isPinned {
            try? await mac.api.registerPush(token: token, environment: environment, bundleID: bundle)
        }
    }

    // MARK: - Reading

    func refreshAll() async {
        await refreshHome()
        async let options = try? backend?.options()
        async let usage = try? backend?.usage()
        async let todos = try? backend?.todos()
        if let found = await options { self.options = found }
        if let found = await usage { took(found) }
        if let found = await todos { self.todos = found }
    }

    func refreshHome() async {
        guard let backend else { return }
        do {
            let found = try await backend.home()
            home = found
            loaded = true
            land()
            problem = nil
            issue = nil
            switchedOff = false
            openPinIfNew(found.pinned)
            if demo { return }
            await answered()
            await liveActivities.sync(found.sessions, enabled: liveActivitiesOn, api: current?.api)
            WidgetSnapshotStore.save(home: found, mac: current?.macLabel ?? "")
            let count = found.needsYouCount
            try? await UNBadge.set(count)
        } catch {
            loaded = true
            note(error)
        }
    }

    func refreshTodos() async {
        if let found = try? await backend?.todos() { todos = found }
    }

    func refreshUsage() async {
        if let found = try? await backend?.usage() { took(found) }
    }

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

    /// The first screen: the session that needs the owner, else the newest; the new-session
    /// screen when there are none. Once only, and never over a session the owner opened.
    func land() {
        guard !landed else { return }
        landed = true
        if openSession == nil, let id = home.landingID { openSession = id }
    }

    func open(session id: Int) {
        landed = true
        openSession = id
        path = []
        drawerOpen = false
        panel = nil
    }

    func openChanges(_ id: Int) {
        open(session: id)
        if split { pane = .changes } else { path = [.changes(id)] }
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

    /// ✎: the new-session screen.
    func startNew() {
        landed = true
        openSession = nil
        path = []
        drawerOpen = false
        panel = nil
    }

    /// The Inbox, the Queue or Settings, from the drawer.
    func show(_ panel: Panel) {
        drawerOpen = false
        self.panel = panel
    }

    /// A card from the Inbox or a push: inside its session (G4), or on its own when it has none.
    func show(card: PhoneCard) {
        if let id = card.taskID {
            open(session: id)
        } else {
            panel = nil
            sheetCard = card
        }
    }

    /// A notification tapped: a handoff or a finished/failed session opens its session; a card
    /// opens its sheet once the home view has it.
    func open(push userInfo: [AnyHashable: Any]) {
        guard let push = JarvisPush(userInfo: userInfo) else { return }
        let jarvis = userInfo["jarvis"] as? [String: Any] ?? [:]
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
    /// opens the drawer.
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
        default: panel = nil; path = []; drawerOpen = true
        }
    }

    // MARK: - Doing

    /// Answers a card (Face ID first for a risky yes, as the Mac asks Touch ID). False when
    /// the owner didn't confirm or the Mac didn't take it.
    @discardableResult
    func answer(_ card: PhoneCard, _ choice: ApprovalChoice, feedback: String? = nil) async -> Bool {
        if card.macOnly && !choice.isNegative { return false }
        if card.needsFaceID(choice) {
            guard await OwnerCheck.confirm("Allow this on your Mac") else { return false }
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
        forgetSessions()
        backend = fixture
        MacRouter.pairingSource = { nil }
        home = fixture.homeNow
        options = fixture.optionsNow
        usage = fixture.usageNow
        todos = fixture.todosNow
        problem = nil
        issue = nil
        switchedOff = false
        relayed = false
        macAsleep = false
        tellWhenBack = false
        #if DEBUG
        demoLink = EdenDebug.macLink
        #endif
        loaded = true
        path = []
        openSession = nil
        panel = nil
        drawerOpen = false
        landed = false
        land()
    }

    /// Back to the pairing screen (or the Macs this iPhone really is paired with).
    func endDemo() {
        demo = false
        panel = nil
        drawerOpen = false
        sheetCard = nil
        macs = MacStore.load()
        select(MacStore.current(in: macs))
    }
}

/// The app icon's badge: what waits on the owner.
enum UNBadge {
    @MainActor static func set(_ count: Int) async throws {
        try await UNUserNotificationCenter.current().setBadgeCount(count)
    }
}

import UserNotifications
