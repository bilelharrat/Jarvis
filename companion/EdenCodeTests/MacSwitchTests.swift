import XCTest
@testable import EdenCode

/// What belongs to one Mac stays with it (the 2026-11-15 sweep): the terminal's Face ID unlock,
/// the full-screen terminal, a home answer still on its way; and what the app tells the Macs
/// (the push token, a removal, the badge) is tried again until it's taken.
@MainActor
final class MacSwitchTests: XCTestCase {
    private func mac(_ name: String, _ byte: String) -> Pairing {
        Pairing(baseURL: URL(string: "https://\(name).local:8765")!, token: "t-\(name)", macName: name,
                pairedAt: Date(), fingerprint: String(repeating: byte, count: 32))
    }

    private func until(_ what: String, timeout: Double = 5, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(done(), what)
    }

    private func home(_ ids: [Int], needsYou: Bool = false) -> PhoneHome {
        PhoneHome(sessions: ids.map { PhoneSummary(id: $0, title: "s\($0)", project: "p", status: needsYou ? .needsYou : .working) })
    }

    /// The Keychain as a dictionary (an unsigned test build can't write the real one), put in
    /// MacStore for the test and taken out after.
    final class FakeKeychain: @unchecked Sendable {
        var items: [String: Data] = [:]
        var locked = false
        private let read = MacStore.read, write = MacStore.write
        init() {
            MacStore.read = { [unowned self] account in
                self.locked ? .failure(Keychain.Failure(status: errSecInteractionNotAllowed)) : .success(self.items[account])
            }
            MacStore.write = { [unowned self] data, account in self.items[account] = data }
        }
        func restore() {
            MacStore.read = read
            MacStore.write = write
        }
    }

    /// One way through a gate: the call waits on it until the test opens it.
    final class Gate: @unchecked Sendable {
        private var waiting: CheckedContinuation<Void, Never>?
        private var opened = false
        private(set) var entered = false
        func wait() async {
            entered = true
            if opened { return }
            await withCheckedContinuation { waiting = $0 }
        }
        func open() {
            opened = true
            waiting?.resume()
            waiting = nil
        }
    }

    // MARK: - The terminal (R2-23, R2-24)

    /// Session 5's terminal unlocked on Mac A isn't unlocked for Mac B's session 5.
    func testATerminalUnlockedOnOneMacIsLockedOnAnother() {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        store.select(mac("a", "1a"))
        defer { store.select(nil) }
        store.terminalUnlocked.insert(5)
        store.phoneTerminal = 5
        store.select(mac("b", "1b"))
        XCTAssertFalse(store.terminalUnlocked.contains(5), "Mac B's session 5 opens without Face ID")
        XCTAssertNil(store.phoneTerminal)
    }

    /// The iPhone's terminal cover goes with its session (a notification opening another, the
    /// list, the iPad's layout), so opening the session later doesn't open the shell by itself.
    func testThePhonesTerminalGoesWithItsSession() {
        let store = EdenCodeStore()
        store.startDemo()
        defer { store.endDemo() }
        store.open(session: 5)
        store.phoneTerminal = 5
        store.open(session: 7)
        XCTAssertNil(store.phoneTerminal, "session 5's terminal stayed up behind session 7")
        store.open(session: 5)
        XCTAssertNil(store.phoneTerminal)

        store.phoneTerminal = 5
        store.goHome()
        XCTAssertNil(store.phoneTerminal)

        store.open(session: 5)
        store.phoneTerminal = 5
        store.split = true
        XCTAssertNil(store.phoneTerminal, "the iPhone's terminal stayed set under the iPad's layout")
    }

    // MARK: - Home answers (R3-72, R3-80)

    /// Mac A's home, still on its way when the owner switches to Mac B, never lands as B's.
    func testAHomeFromThePreviousMacIsDropped() async throws {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let a = Recorder()
        let gate = Gate()
        await a.setArchives(true, home: home([1, 2]))
        await a.holdNextHome { await gate.wait() }
        store.use(testBackend: a)
        let refresh = Task { await store.refreshHome() }
        try await until("A's home was asked") { gate.entered }
        let b = Recorder()
        await b.setArchives(true, home: home([9]))
        store.use(testBackend: b)
        gate.open()
        await refresh.value
        XCTAssertEqual(store.home.sessions.map(\.id), [], "Mac A's sessions landed as Mac B's")
        await store.refreshHome()
        XCTAssertEqual(store.home.sessions.map(\.id), [9])
    }

    /// The 5 s poll's answer, older than an Allow's own refresh, doesn't put the answered card back.
    func testAnOlderHomeAnswerDoesNotOverwriteANewerOne() async throws {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let mac = Recorder()
        let gate = Gate()
        await mac.setArchives(true, home: home([5], needsYou: true))
        await mac.holdNextHome { await gate.wait() }
        store.use(testBackend: mac)
        let poll = Task { await store.refreshHome() }
        try await until("the poll was asked") { gate.entered }
        await mac.setArchives(true, home: home([5]))
        await store.refreshHome()  // (after the Allow: the card is gone)
        XCTAssertEqual(store.home.sessions.first?.status, .working)
        gate.open()
        await poll.value
        XCTAssertEqual(store.home.sessions.first?.status, .working, "the older answer put the answered card back")
    }

    // MARK: - The badge (R3-82)

    /// A badge write iOS refused is written again on the next refresh with the same count.
    func testAFailedBadgeWriteIsTriedAgain() async throws {
        final class Writes: @unchecked Sendable { var counts: [Int] = []; var fail = true }
        let writes = Writes()
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        store.setBadge = { count in
            writes.counts.append(count)
            if writes.fail { writes.fail = false; throw JarvisError.timedOut }
        }
        let mac = Recorder()
        await mac.setArchives(true, home: home([1, 2, 3], needsYou: true))
        store.use(testBackend: mac)
        await store.refreshHome()
        try await until("the first write") { writes.counts.count == 1 }
        try await Task.sleep(for: .milliseconds(100))
        await store.refreshHome()
        try await until("the count wasn't written again after it failed") { writes.counts.count == 2 }
        XCTAssertEqual(writes.counts, [3, 3])
        // Taken: the same count again isn't written again.
        await store.refreshHome()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(writes.counts, [3, 3])
    }

    // MARK: - Push registration (R3-74, R3-81)

    /// A Mac asleep when iOS hands over a new token is sent it once it's back.
    func testAPushTokenAMacDidNotTakeIsSentAgain() async {
        final class Calls: @unchecked Sendable { var hosts: [String] = []; var asleep = true }
        let calls = Calls()
        let store = EdenCodeStore()
        let a = mac("a", "2a"), b = mac("b", "2b")
        store.use(testMacs: [a, b])
        store.pushRegister = { api, token in
            calls.hosts.append(api.baseURL.host ?? "")
            XCTAssertEqual(token, "tok")
            if api.baseURL.host == "a.local" && calls.asleep { throw JarvisError.unreachable("asleep") }
        }
        await store.registerPush(token: "tok")
        XCTAssertEqual(store.pushPending, [MacStore.key(a)])
        await store.registerPending()
        XCTAssertEqual(store.pushPending, [MacStore.key(a)])
        calls.asleep = false
        await store.registerPending()
        XCTAssertTrue(store.pushPending.isEmpty)
        XCTAssertEqual(calls.hosts, ["a.local", "b.local", "a.local", "a.local"])
    }

    /// A Mac removed while asleep is told this iPhone is gone once it can hear it, and not before
    /// it's forgotten (kept across launches in the Keychain).
    func testARemovedMacIsToldUntilItHears() async {
        final class Calls: @unchecked Sendable { var hosts: [String] = []; var asleep = true }
        let calls = Calls()
        let keychain = FakeKeychain()
        defer { keychain.restore() }
        let store = EdenCodeStore()
        let a = mac("a", "3a")
        store.use(testMacs: [a])
        store.pushUnregister = { api in
            calls.hosts.append(api.baseURL.host ?? "")
            if calls.asleep { throw JarvisError.unreachable("asleep") }
        }
        store.remove(a)
        XCTAssertEqual(MacStore.unregistering.map(\.macName), ["a"])
        await store.unregisterRemoved()
        XCTAssertEqual(MacStore.unregistering.map(\.macName), ["a"], "forgotten while the Mac never heard")
        calls.asleep = false
        await store.unregisterRemoved()
        XCTAssertTrue(MacStore.unregistering.isEmpty)
        XCTAssertEqual(calls.hosts.last, "a.local")
        store.select(nil)
    }

    // MARK: - Live Activities and the widget (R3-73, R3-76, R2-58)

    /// Activities a Mac starts by push send their tokens to the Mac in use, not the first one.
    func testLiveActivityTokensFollowTheMacInUse() {
        let live = EdenLiveActivities()
        let a = mac("a", "5a").api, b = mac("b", "5b").api
        live.listen(api: a)
        XCTAssertEqual(live.observingMac, a.baseURL)
        live.listen(api: b)
        XCTAssertEqual(live.observingMac, b.baseURL, "Mac B's activities would register with Mac A")
    }

    /// The widget is written again when only its running count or its Mac changed.
    func testTheWidgetIsWrittenWhenAnythingItShowsChanged() {
        let item = EdenWidgetSnapshot.Item(id: 1, title: "t", project: "p", status: "working")
        let old = EdenWidgetSnapshot(mac: "Studio", needsYou: 0, working: 5, items: [item], at: Date(timeIntervalSince1970: 0))
        var new = old
        new.at = Date()
        XCTAssertFalse(new.differs(from: old), "only the time changed")
        new.working = 4
        XCTAssertTrue(new.differs(from: old), "the running count changed and the widget kept 5")
        new.working = 5
        new.mac = "MacBook Air"
        XCTAssertTrue(new.differs(from: old), "another Mac and the widget kept the old name")
        XCTAssertTrue(new.differs(from: nil))
        XCTAssertEqual(EdenWidgetSnapshot.spokenNeedsYou(3), "Eden Code: 3 sessions need you")
        XCTAssertEqual(EdenWidgetSnapshot.spokenNeedsYou(1), "Eden Code: 1 session needs you")
    }

    // MARK: - The Keychain (R2-61)

    /// A Keychain that can't be read yet isn't "no Macs": nothing is saved over the list, and
    /// it's read again once it can be.
    func testAnUnreadableKeychainIsNotNoMacs() throws {
        let a = mac("a", "4a"), b = mac("b", "4b")
        let keychain = FakeKeychain()
        defer { keychain.restore() }
        let stored = try JSONEncoder().encode([a, b])
        keychain.items[MacStore.account] = stored
        keychain.locked = true
        XCTAssertNil(MacStore.loadChecked())
        let store = EdenCodeStore()
        store.pushUnregister = { _ in }
        XCTAssertTrue(store.macsUnread)
        XCTAssertTrue(store.macs.isEmpty)
        // A removal while it's unreadable doesn't save the empty list over the two Macs.
        store.remove(mac("c", "4c"))
        XCTAssertEqual(keychain.items[MacStore.account], stored, "the stored Macs were overwritten")
        // Readable again: the two come back.
        keychain.locked = false
        store.reloadMacsIfUnread()
        XCTAssertFalse(store.macsUnread)
        XCTAssertEqual(store.macs.map(\.macName), ["a", "b"])
        store.select(nil)
    }
}

/// The rest of the sweep's screens, in their rules (the 2026-11-15 sweep).
@MainActor
final class SweepScreensTests: XCTestCase {
    private func until(_ what: String, timeout: Double = 5, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(done(), what)
    }

    /// A receipts fetch that failed is asked again, and the turn gets its cost (R3-83).
    func testAFailedReceiptsFetchIsTriedAgain() async throws {
        let saved = SessionModel.receiptsBackoff
        SessionModel.receiptsBackoff = .milliseconds(50)
        defer { SessionModel.receiptsBackoff = saved }
        let mac = Recorder()
        await mac.fail("receipts", with: JarvisError.timedOut)
        let model = SessionModel(id: 5, backend: mac)
        await model.loadReceipts()
        XCTAssertFalse(model.receiptsFetched)
        await mac.fail("receipts", with: nil)
        try await until("the receipts weren't asked again") { model.receiptsFetched }
        let asked = await mac.receiptsAsked
        XCTAssertGreaterThanOrEqual(asked, 2)
        model.forget()
    }

    /// A session watched for hours keeps its newest entries, and the ones let go of come back
    /// a page at a time (R3-84).
    func testALongTranscriptKeepsItsNewestAndReadsBackTheRest() async {
        let (most, keep) = (SessionModel.most, SessionModel.keep)
        SessionModel.most = 300
        SessionModel.keep = 200
        defer { SessionModel.most = most; SessionModel.keep = keep }
        func entries(_ range: ClosedRange<Int>) -> [PhoneEntry] { range.map { PhoneEntry(i: $0, role: .assistant, text: "e\($0)") } }
        let mac = Recorder()
        await mac.setTranscript(entries(1...350), knowsTail: true)
        let model = SessionModel(id: 5, backend: mac)
        var first = PhoneView(id: 5)
        first.entries = entries(1...100)
        first.before = 0
        first.next = 100
        model.apply(first)
        var more = PhoneView(id: 5)
        more.entries = entries(101...350)
        more.next = 350
        model.apply(more)
        XCTAssertEqual(model.entries.count, 200, "the transcript grows without end")
        XCTAssertEqual(model.entries.first?.i, 151)
        XCTAssertEqual(model.olderBefore, 151)
        await model.loadOlder()
        XCTAssertEqual(model.entries.first?.i, 51)
        XCTAssertEqual(model.entries.last?.i, 350)
    }

    /// The Queue says "No to-dos" only once the Mac's to-dos have come (R3-91).
    func testTheQueueWaitsForTheMacsToDos() async {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        store.select(nil)
        XCTAssertFalse(store.todosLoaded)
        store.use(testBackend: Recorder())
        await store.refreshTodos()
        XCTAssertTrue(store.todosLoaded)
        store.startDemo()
        XCTAssertTrue(store.todosLoaded)
        store.endDemo()
    }

    /// An open pane leaves the session its 520 pt on an 11-inch iPad in portrait (R2-57).
    func testAPaneLeavesTheSessionItsWidth() {
        let portrait = IPadHome.layout(width: 834, pane: true)
        XCTAssertGreaterThanOrEqual(834 - portrait.pane, IPadHome.minSession, "the session is squeezed under its minimum")
        XCTAssertFalse(portrait.sidebar)
        let landscape = IPadHome.layout(width: 1366, pane: true)
        XCTAssertEqual(landscape.pane, IPadHome.paneWidth)
        XCTAssertTrue(landscape.sidebar)
        XCTAssertEqual(IPadHome.layout(width: 834, pane: false).pane, 0)
    }

    /// What's typed survives the screen being built again (a new text size), and goes with
    /// the Mac (R3-86).
    func testTypedWordsSurviveTheScreensBeingBuiltAgain() {
        let store = EdenCodeStore()
        store.startDemo()
        defer { store.endDemo() }
        store.draft("session:5").text = "half a thought"
        XCTAssertEqual(store.draft("session:5").text, "half a thought")
        store.pairingDraft.address = "studio.local"
        XCTAssertEqual(store.pairingDraft.address, "studio.local")
        store.startDemo()
        XCTAssertEqual(store.draft("session:5").text, "", "another Mac's session kept the words")
    }

    /// The Mac window's page opens only web pages and mail outside the app, by a link or by
    /// window.open (R3-77).
    func testTheMacWindowOpensOnlyWebPagesAndMail() {
        XCTAssertTrue(PinnedWebView.Coordinator.opensOutside(URL(string: "https://example.com")!))
        XCTAssertTrue(PinnedWebView.Coordinator.opensOutside(URL(string: "mailto:me@example.com")!))
        XCTAssertFalse(PinnedWebView.Coordinator.opensOutside(URL(string: "shortcuts://run-shortcut?name=x")!))
        XCTAssertFalse(PinnedWebView.Coordinator.opensOutside(URL(string: "itms-services://?action=download-manifest")!))
    }
}
