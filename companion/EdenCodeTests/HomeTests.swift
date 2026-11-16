import XCTest
@testable import EdenCode

/// The iPhone's home (the redesign's 1 A and 9 B, 2026-11-11): what the Mac's list says of each
/// session (its step and when it began, archived), how the list groups them (Needs you,
/// Working, Recent), the times on its rows, the project chip's order and lines, and the
/// new-session bar's start, archive and stop, on the demo and on a Mac that says no.
final class HomeTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try LiveBackend.decode(T.self, Data(json.utf8))
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    // MARK: - What the Mac says

    func testAWorkingSessionCarriesItsStepAndWhenItBegan() throws {
        let row = try decode(PhoneSummary.self, """
            {"id": 5, "title": "Fix share-sheet crash", "project": "askeden", "status": "working",
             "step": "Running tests · 3 of 41", "step_since": 1762000000.25, "archived": false}
            """)
        XCTAssertEqual(row.step, "Running tests · 3 of 41")
        XCTAssertEqual(row.stepSince, Date(timeIntervalSince1970: 1_762_000_000.25))
        XCTAssertFalse(row.archived)
        // An older Mac's row: no step, no time, not archived.
        let old = try decode(PhoneSummary.self, #"{"id": 4, "title": "a", "project": "p", "status": "done"}"#)
        XCTAssertEqual(old.step, "")
        XCTAssertNil(old.stepSince)
        XCTAssertFalse(old.archived)
        XCTAssertTrue(try decode(PhoneSummary.self, #"{"id": 3, "status": "done", "archived": true}"#).archived)
    }

    func testOptionsSayTheEffortsAndTheOneASessionStartsWith() throws {
        let options = try decode(PhoneOptions.self, """
            {"models": [], "efforts": ["low", "medium", "high", "xhigh", "max"],
             "defaults": {"model": "claude:opus", "mode": "ask", "effort": "medium"}}
            """)
        XCTAssertEqual(options.efforts, CodeEfforts.all)
        XCTAssertEqual(options.defaultEffort, "medium")
        let old = try decode(PhoneOptions.self, #"{"defaults": {"model": "m"}}"#)
        XCTAssertEqual(old.efforts, [])
        XCTAssertEqual(old.defaultEffort, "")
        XCTAssertEqual(CodeEfforts.name("xhigh"), "Extra high")
        XCTAssertEqual(ModelMenu.short("Claude Opus 5.5"), "Opus 5.5")
        XCTAssertEqual(ModelMenu.short("GPT-6.1 Sol"), "GPT-6.1 Sol")
    }

    // MARK: - The list

    private func card(_ id: String, task: Int?, question: String = "Run?") -> PhoneCard {
        PhoneCard(approval: Approval(id: id, question: question, detail: "", choices: Approval.defaultChoices, source: .code, taskID: task))
    }

    func testTheListIsNeedsYouThenWorkingThenRecent() {
        let now = Date(timeIntervalSince1970: 1_762_000_000)
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let home = PhoneHome(sessions: [
            PhoneSummary(id: 9, title: "Newest work", project: "p", status: .working, updatedAt: ago(30)),
            PhoneSummary(id: 8, title: "Waiting, by its card", project: "p", status: .working, updatedAt: ago(5)),
            PhoneSummary(id: 7, title: "Older work", project: "p", status: .working, updatedAt: ago(1)),
            PhoneSummary(id: 6, title: "Waiting, by its status", project: "p", status: .needsYou, updatedAt: ago(2)),
            PhoneSummary(id: 5, title: "Done", project: "p", status: .done, updatedAt: ago(60)),
            PhoneSummary(id: 4, title: "Resting", project: "p", status: .resting, updatedAt: ago(10)),
            PhoneSummary(id: 3, title: "Archived", project: "p", status: .done, updatedAt: ago(1), archived: true),
            PhoneSummary(id: 2, title: "Archived but asking", project: "p", status: .working, updatedAt: ago(90), archived: true),
            PhoneSummary(id: 1, title: "Failed", project: "p", status: .failed),
        ], attention: [card("a", task: 8, question: "Can I add the passkeys table?"), card("b", task: 8), card("c", task: 2)])
        let sections = home.homeSections()
        XCTAssertEqual(sections.map(\.title), ["Needs you", "Working", "Recent"])
        XCTAssertEqual(sections[0].sessions.map(\.id), [6, 8, 2])  // newest first; an archived one that asks stays
        XCTAssertEqual(sections[1].sessions.map(\.id), [9, 7])     // the Mac's order, steady while they work
        XCTAssertEqual(sections[2].sessions.map(\.id), [4, 5, 1])  // newest first; one without a time last
        XCTAssertEqual(home.question(for: sections[0].sessions[1]), "Can I add the passkeys table?")
        XCTAssertEqual(home.cardCount(for: sections[0].sessions[1]), 2)
        XCTAssertNil(home.question(for: sections[0].sessions[0]))
        // The back button's count: the other sessions that wait on the owner.
        XCTAssertEqual(home.needsYouCount(besides: 8), 2)
        XCTAssertEqual(home.needsYouCount(besides: 5), 3)
        // Empty groups go.
        let quiet = PhoneHome(sessions: [PhoneSummary(id: 1, title: "x", project: "p", status: .done)])
        XCTAssertEqual(quiet.homeSections().map(\.kind), [.recent])
        XCTAssertTrue(PhoneHome().homeSections().isEmpty)
    }

    func testTheRowsTimes() {
        let calendar = calendar
        // Wednesday 11 November 2026, 15:00 in London.
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 11, hour: 15))!
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        XCTAssertEqual(HomeTime.when(ago(0.5), now: now, calendar: calendar), "Now")
        XCTAssertEqual(HomeTime.when(ago(9), now: now, calendar: calendar), "9 min")
        XCTAssertEqual(HomeTime.when(ago(70), now: now, calendar: calendar), "1 hr")
        XCTAssertEqual(HomeTime.when(ago(60 * 14), now: now, calendar: calendar), "14 hr")  // 01:00 today
        XCTAssertEqual(HomeTime.when(ago(60 * 20), now: now, calendar: calendar), "Yesterday")
        XCTAssertEqual(HomeTime.when(ago(60 * 24 * 3), now: now, calendar: calendar), "Sunday")
        XCTAssertEqual(HomeTime.when(ago(60 * 24 * 30), now: now, calendar: calendar), "Oct 12")
        XCTAssertEqual(HomeTime.when(calendar.date(from: DateComponents(year: 2025, month: 3, day: 2))!, now: now, calendar: calendar), "Mar 2, 2025")
        XCTAssertEqual(HomeTime.when(nil, now: now, calendar: calendar), "")
        // A minute before midnight, seen a minute after it: minutes, not "Yesterday".
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 0, minute: 1))!
        XCTAssertEqual(HomeTime.when(midnight.addingTimeInterval(-120), now: midnight, calendar: calendar), "2 min")
        // The project menu's line.
        XCTAssertEqual(HomeTime.ago(ago(25), now: now, calendar: calendar), "25 min ago")
        XCTAssertEqual(HomeTime.ago(ago(70), now: now, calendar: calendar), "1 hr ago")
        XCTAssertEqual(HomeTime.ago(ago(60 * 20), now: now, calendar: calendar), "Yesterday")
        XCTAssertEqual(HomeTime.ago(ago(0.2), now: now, calendar: calendar), "just now")
        // How long a step has run, for VoiceOver.
        XCTAssertEqual(HomeTime.spoken(since: now.addingTimeInterval(-102), now: now), "1 minute, 42 seconds")
    }

    func testTheProjectChipsMenuLeadsWithTheOnesUsedLast() {
        let now = Date(timeIntervalSince1970: 1_762_000_000)
        let home = PhoneHome(sessions: [
            PhoneSummary(id: 5, title: "a", project: "askeden", status: .working, updatedAt: now.addingTimeInterval(-120)),
            PhoneSummary(id: 7, title: "b", project: "askeden", status: .working, updatedAt: now.addingTimeInterval(-2400)),
            PhoneSummary(id: 4, title: "c", project: "eden messenger", status: .done, updatedAt: now.addingTimeInterval(-1500)),
            PhoneSummary(id: 3, title: "d", project: "model router", status: .resting, updatedAt: now.addingTimeInterval(-4200)),
        ])
        let projects = [PhoneOptions.Project(name: "zeta", branch: "main"), PhoneOptions.Project(name: "model router", branch: "log-cleanup"),
                        PhoneOptions.Project(name: "eden messenger", branch: "redesign"), PhoneOptions.Project(name: "askeden", branch: "main"),
                        PhoneOptions.Project(name: "alpha")]
        let byUse = home.projectsByUse(projects)
        XCTAssertEqual(byUse.map(\.project.name), ["askeden", "eden messenger", "model router", "zeta", "alpha"])
        XCTAssertEqual(byUse[0].working, 2)
        XCTAssertEqual(ProjectChip.subtitle(byUse[0], now: now), "main · 2 working")
        XCTAssertEqual(ProjectChip.subtitle(byUse[1], now: now), "redesign · 25 min ago")
        XCTAssertEqual(ProjectChip.subtitle(byUse[2], now: now), "log-cleanup · 1 hr ago")
        XCTAssertEqual(ProjectChip.subtitle(byUse[3], now: now), "main")
        XCTAssertEqual(ProjectChip.subtitle(byUse[4], now: now), "")
    }

    // MARK: - The demo

    /// DESIGN.md: never show "Jarvis". The demo's third project had the owner's own name.
    func testTheDemoNeverSaysJarvis() {
        let demo = DemoBackend()
        let home = demo.homeNow
        let words = home.sessions.flatMap { [$0.title, $0.project, $0.step] }
            + demo.optionsNow.projects.flatMap { [$0.name, $0.branch] }
            + home.attention.map(\.approval.question)
        XCTAssertFalse(words.contains { $0.lowercased().contains("jarvis") }, words.filter { $0.lowercased().contains("jarvis") }.joined(separator: ", "))
        XCTAssertTrue(demo.optionsNow.projects.contains { $0.name == DemoBackend.thirdProject })
    }

    /// The mockups' working rows: their steps, the time each began counting from.
    func testTheDemosWorkingSessionsHaveTheirSteps() {
        let home = DemoBackend().homeNow
        let working = home.homeSections().first { $0.kind == .working }?.sessions ?? []
        XCTAssertEqual(working.map(\.title), ["Fix share-sheet crash", "VoiceOver labels"])
        XCTAssertEqual(working.map(\.step), ["Running tests · 3 of 41", "Editing SettingsView.swift"])
        XCTAssertTrue(working.allSatisfy { $0.stepSince != nil })
    }

    // MARK: - Doing

    @MainActor
    func testANewTaskStartsAtTheTopOfWorkingAndTheChipKeepsItsProject() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        let task = store.newTask
        task.project = ""
        task.pickProject(store.home.projectsByUse(store.options.projects))
        XCTAssertEqual(task.project, "askeden", "the chip didn't start on the project used last")
        XCTAssertEqual(task.label(store.options).model, "Opus 5.5")
        XCTAssertEqual(task.label(store.options).effort, "Medium")
        task.project = DemoBackend.thirdProject
        let started = await task.start("Settings opens slowly on the Mac. Find out why.", pictures: [], store: store)
        let id = try XCTUnwrap(started)
        let working = try XCTUnwrap(store.home.homeSections().first { $0.kind == .working })
        XCTAssertEqual(working.sessions.first?.id, id)
        XCTAssertEqual(working.sessions.first?.step, "Starting")
        XCTAssertEqual(working.sessions.first?.project, DemoBackend.thirdProject)
        XCTAssertEqual(store.freshSession, id)
        XCTAssertEqual(task.project, DemoBackend.thirdProject, "the chip lost its project")
        XCTAssertTrue(store.path.isEmpty, "a start left the list")
        XCTAssertNil(task.problem)
        // The next one follows at once, above it.
        let after = await task.start("And the About pane too.", pictures: [], store: store)
        let next = try XCTUnwrap(after)
        XCTAssertEqual(store.home.homeSections().first { $0.kind == .working }?.sessions.prefix(2).map(\.id), [next, id])
    }

    /// The label says the model a session starts on and, when the Mac says one, its effort; a
    /// phone never starts one in Bypass or Auto, whatever the Mac's default.
    @MainActor
    func testTheNewTaskLabelAndMode() {
        let older = PhoneOptions(models: [PhoneOptions.Model(ref: "claude:sonnet", name: "Claude Sonnet 5.5"),
                                          PhoneOptions.Model(ref: "router", name: "Model Router", router: true)],
                                 defaultModel: "claude:sonnet", defaultMode: "auto")
        let task = NewTask()
        XCTAssertEqual(task.label(older).model, "Sonnet 5.5")
        XCTAssertEqual(task.label(older).effort, "")  // an older Mac says no effort: none shown
        XCTAssertEqual(task.mode(older), "ask")       // its default is Bypass: Manual from a phone
        task.effort = "xhigh"
        task.modelRef = "router"
        XCTAssertEqual(task.label(older).model, "Model Router")
        XCTAssertEqual(task.label(older).effort, "Extra high")
        task.mode = "edits"
        XCTAssertEqual(task.mode(older), "edits")
        var newer = older
        newer.defaultMode = "edits"
        newer.defaultEffort = "medium"
        let fresh = NewTask()
        XCTAssertEqual(fresh.mode(newer), "edits")
        XCTAssertEqual(fresh.label(newer).effort, "Medium")
    }

    @MainActor
    func testANewTaskSaysWhyItDidntStart() async {
        let store = EdenCodeStore()
        store.startDemo()
        let task = store.newTask
        task.project = ""
        let none = await task.start("Something", pictures: [], store: store)
        XCTAssertNil(none)
        XCTAssertEqual(task.problem, "Choose a project first.")
        task.project = "askeden"
        task.problem = nil
        let blank = await task.start("   \n", pictures: [], store: store)
        XCTAssertNil(blank)
        XCTAssertNil(task.problem)  // (nothing to start: nothing to say)
    }

    @MainActor
    func testArchiveTakesTheRowOffAtOnce() async {
        let store = EdenCodeStore()
        store.startDemo()
        XCTAssertTrue(store.home.homeSections().flatMap(\.sessions).contains { $0.id == 4 })
        let ok = await store.archive(session: 4)
        XCTAssertTrue(ok)
        XCTAssertFalse(store.home.homeSections().flatMap(\.sessions).contains { $0.id == 4 })
        XCTAssertTrue(store.home.sessions.first { $0.id == 4 }?.archived ?? false)
    }

    /// A Mac that doesn't take it: the row comes back, and the list says why.
    @MainActor
    func testArchiveThatTheMacRefusesPutsTheRowBack() async {
        let store = EdenCodeStore()
        let mac = Recorder()
        let home = PhoneHome(sessions: [PhoneSummary(id: 4, title: "Chat list redesign", project: "p", status: .done)])
        await mac.setArchives(false, home: home)
        store.use(testBackend: mac)
        store.home = home
        let ok = await store.archive(session: 4)
        XCTAssertFalse(ok)
        XCTAssertEqual(store.home.homeSections().flatMap(\.sessions).map(\.id), [4])
        XCTAssertNotNil(store.problem)
        let calls = await mac.calls
        XCTAssertEqual(calls, ["archive 4 true"])
    }

    /// A Mac from before the archive route says nothing of it in its list: what this iPhone
    /// archived stays off the list all the same.
    @MainActor
    func testWhatThisIPhoneArchivedStaysOffAnOlderMacsList() async {
        let store = EdenCodeStore()
        let mac = Recorder()
        let home = PhoneHome(sessions: [PhoneSummary(id: 4, title: "a", project: "p", status: .done),
                                        PhoneSummary(id: 3, title: "b", project: "p", status: .done)])
        await mac.setArchives(true, home: home)
        store.use(testBackend: mac)
        store.home = home
        let ok = await store.archive(session: 4)
        XCTAssertTrue(ok)
        await store.refreshHome()
        XCTAssertEqual(store.home.homeSections().flatMap(\.sessions).map(\.id), [3])
    }

    /// The Live Activities' sync asks the Mac for each live session's state (up to 10 s over the
    /// relay): the list doesn't wait for it, and refreshes while one runs leave one more sync,
    /// with the newest list, for after it.
    @MainActor
    func testTheListDoesNotWaitForTheLiveActivitiesSync() async throws {
        @MainActor final class Syncs {
            var lists: [[Int]] = []
            var held: CheckedContinuation<Void, Never>?
        }
        let store = EdenCodeStore()
        let mac = Recorder()
        let syncs = Syncs()
        store.use(testBackend: mac)
        store.syncLive = { _, sessions in
            syncs.lists.append(sessions.map(\.id))
            // (the first one held, as a Mac that's slow to answer over the relay)
            if syncs.lists.count == 1 { await withCheckedContinuation { syncs.held = $0 } }
        }
        func home(_ ids: [Int]) -> PhoneHome {
            PhoneHome(sessions: ids.map { PhoneSummary(id: $0, title: "s\($0)", project: "p", status: .working) })
        }
        func until(_ what: String, _ done: () -> Bool) async throws {
            for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(done(), what)
        }

        await mac.setArchives(true, home: home([4]))
        await store.refreshHome()
        XCTAssertEqual(store.home.sessions.map(\.id), [4])
        try await until("the first sync to start") { syncs.held != nil }

        // While it's held, two more refreshes: each list is there at once.
        await mac.setArchives(true, home: home([4, 5]))
        await store.refreshHome()
        XCTAssertEqual(store.home.sessions.map(\.id), [4, 5])
        await mac.setArchives(true, home: home([4, 5, 6]))
        await store.refreshHome()
        XCTAssertEqual(store.home.sessions.map(\.id), [4, 5, 6])
        XCTAssertEqual(syncs.lists, [[4]], "a second sync began while the first ran")

        syncs.held?.resume()
        try await until("one more sync, with the newest list") { syncs.lists.count == 2 }
        XCTAssertEqual(syncs.lists, [[4], [4, 5, 6]])
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(syncs.lists.count, 2, "the list between was synced too")
    }

    /// The app's words grow with every Dynamic Type size, AX4 and AX5 too: the app no longer
    /// stops at AX3 (R3-85).
    func testTheAppsWordsGrowThroughAX5() {
        XCTAssertEqual(EdenType.scaled(17, at: .large), 17, accuracy: 0.01)
        let ax3 = EdenType.scaled(17, at: .accessibilityExtraLarge)
        let ax4 = EdenType.scaled(17, at: .accessibilityExtraExtraLarge)
        let ax5 = EdenType.scaled(17, at: .accessibilityExtraExtraExtraLarge)
        XCTAssertGreaterThan(ax3, 17)
        XCTAssertGreaterThan(ax4, ax3)
        XCTAssertGreaterThan(ax5, ax4)
        XCTAssertEqual(EdenType.sizes.first, .xSmall)
        XCTAssertEqual(EdenType.sizes.last, .accessibility5)
    }

    /// Settings › Text size moves the device's size a step at a time, within xSmall…AX5; none
    /// (the default) is the device's own size, and it's kept on the device (R3-85).
    func testSettingsTextSizeStepsFromTheDevicesSize() {
        XCTAssertEqual(EdenType.drawn(system: .large, steps: 0), .large)
        XCTAssertEqual(EdenType.drawn(system: .large, steps: 2), .xxLarge)
        XCTAssertEqual(EdenType.drawn(system: .large, steps: -1), .medium)
        XCTAssertEqual(EdenType.drawn(system: .accessibility3, steps: 2), .accessibility5)
        XCTAssertEqual(EdenType.drawn(system: .accessibility4, steps: 5), .accessibility5)
        XCTAssertEqual(EdenType.drawn(system: .small, steps: -9), .xSmall)
        XCTAssertEqual(EdenType.stepRange(system: .large), -3...8)
        XCTAssertEqual(EdenType.stepRange(system: .accessibility5), -11...0)
        XCTAssertEqual(EdenType.steps(6, within: .accessibility3), 2)
        XCTAssertEqual(EdenType.stepsSaid(0), "This iPhone’s size")
        XCTAssertEqual(EdenType.stepsSaid(0, device: "iPad"), "This iPad’s size")
        XCTAssertEqual(EdenType.stepsSaid(1), "1 step larger")
        XCTAssertEqual(EdenType.stepsSaid(3), "3 steps larger")
        XCTAssertEqual(EdenType.stepsSaid(-2), "2 steps smaller")
        // Font.eden draws at the size shown: the device's plus the steps.
        let before = (EdenType.shown.system, EdenType.shown.drawn)
        defer { EdenType.shown.system = before.0; EdenType.shown.drawn = before.1 }
        XCTAssertEqual(EdenType.show(system: .large, steps: 3), .xxxLarge)
        XCTAssertEqual(EdenType.shown.system, .large)
        XCTAssertEqual(EdenType.scaled(17), EdenType.scaled(17, at: .extraExtraExtraLarge), accuracy: 0.01)
    }

    @MainActor
    func testStopFromTheListEndsItsTurn() async {
        let store = EdenCodeStore()
        store.startDemo()
        await store.stop(session: 5)
        let sections = store.home.homeSections()
        XCTAssertFalse(sections.first { $0.kind == .working }?.sessions.contains { $0.id == 5 } ?? false)
        XCTAssertEqual(sections.first { $0.kind == .recent }?.sessions.first { $0.id == 5 }?.status, .done)
    }
}

/// The demo, as App Review and a first look see it: each session on its list opens on its own
/// conversation.
final class DemoSessionsTests: XCTestCase {
    /// (2026-11-12: "Chat list redesign" and the list's other sessions opened on the share-sheet
    /// session's conversation; only Passkey sign-in, Fix share-sheet crash and Resume after
    /// restart had words of their own.)
    func testEachSessionOnTheDemosListOpensOnItsOwnConversation() throws {
        let demo = DemoBackend.shared
        demo.reset()
        let shareSheet = try XCTUnwrap(demo.view(5).entries.first?.text)
        for session in demo.homeNow.sessions {
            let view = demo.view(session.id)
            XCTAssertEqual(view.title, session.title)
            let first = try XCTUnwrap(view.entries.first, "\(session.title) has no conversation")
            XCTAssertEqual(first.role, .user, session.title)
            if session.id != 5 { XCTAssertNotEqual(first.text, shareSheet, "\(session.title) opens on the share-sheet session's words") }
            XCTAssertEqual(view.entries.map(\.i), Array(1...view.entries.count), "\(session.title)'s entries are out of order")
        }
        let chatList = demo.view(4)
        XCTAssertTrue(chatList.entries[0].text.contains("chat list"), chatList.entries[0].text)
        // It ends on its reply (read aloud by the round button at rest), 9 minutes after it was
        // asked, as its Lock Screen receipt says ("Took 9 min").
        XCTAssertEqual(chatList.entries.last?.role, .assistant)
        let took = try XCTUnwrap(chatList.entries.last?.at).timeIntervalSince(try XCTUnwrap(chatList.entries.first?.at))
        XCTAssertEqual(took, 9 * 60, accuracy: 1)
        // One at work ends on the step it's on; the failed one says what failed.
        XCTAssertEqual(demo.view(7).entries.last?.stepRunning, true)
        XCTAssertTrue(demo.view(7).entries.last?.text.hasPrefix("Editing SettingsView.swift") ?? false)
        XCTAssertTrue(demo.view(10).entries.contains { $0.failedStep }, "the failed session shows no failed step")
        for session in demo.homeNow.sessions {
            for entry in demo.view(session.id).entries {
                XCTAssertFalse(entry.text.contains("—") || entry.text.localizedCaseInsensitiveContains("jarvis"), entry.text)
            }
        }
    }
}

/// What every screen does when the Mac can't be had (build 13: "production grade"): the Mac
/// unreachable, Eden's relay down, a request timing out, the pairing gone (401), an answer that
/// can't be read (empty or malformed), the Mac asleep. Each says what's wrong in plain words,
/// keeps what it showed and what was typed, ends its spinner, and comes back by itself when
/// the Mac does.
@MainActor
final class FailureStatesTests: XCTestCase {
    private let failures: [(name: String, error: Error, title: String, action: EdenCodeProblem.Action)] = [
        ("unreachable", JarvisError.unreachable("Could not connect to the server."), "Can’t reach your Mac", .retry),
        ("relay down", JarvisError.server(502, nil), "Can’t reach your Mac", .retry),
        ("relay down (Cloudflare)", JarvisError.server(522, nil), "Can’t reach your Mac", .retry),
        ("timed out", JarvisError.timedOut, "Can’t reach your Mac", .retry),
        ("401", JarvisError.unpaired, "Your Mac doesn’t know this iPhone anymore", .pairAgain),
        ("malformed", JarvisError.notJarvis, "Your Mac’s answer didn’t make sense", .retry),
    ]

    private func until(_ what: String, timeout: Double = 5, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(done(), what)
    }

    // MARK: - The words

    /// What the wire brings, as the app reads it: an empty or malformed answer, a 401, a
    /// relay's 502 and 503, a request that timed out.
    func testWhatComesOverTheWireIsReadAsItsProblem() {
        // (Empty, someone else's page, an answer cut off on the way. A field of an unexpected
        // type isn't one of these: the app reads the Mac's answers leniently, as a default.)
        for body in ["", "<html>Sign in to the hotel Wi-Fi</html>", #"{"sessions": [{"id": 5, "title": "Fix the sh"#] {
            XCTAssertThrowsError(try LiveBackend.decode(PhoneHome.self, Data(body.utf8)), body) { error in
                XCTAssertEqual(error as? JarvisError, .notJarvis, body)
            }
        }
        XCTAssertThrowsError(try JarvisAPI.check(status: 401, data: Data())) { XCTAssertEqual($0 as? JarvisError, .unpaired) }
        XCTAssertThrowsError(try JarvisAPI.check(status: 502, data: Data("<html>Bad gateway</html>".utf8))) {
            XCTAssertEqual($0 as? JarvisError, .server(502, nil))
        }
        XCTAssertThrowsError(try JarvisAPI.check(status: 503, data: Data())) { XCTAssertEqual($0 as? JarvisError, .unavailable) }
        XCTAssertEqual(JarvisAPI.map(URLError(.timedOut), delegate: nil) as? JarvisError, .timedOut)
        XCTAssertEqual(JarvisAPI.map(URLError(.cannotConnectToHost), delegate: nil) as? JarvisError,
                       .unreachable(URLError(.cannotConnectToHost).localizedDescription))
    }

    /// Each problem in plain words, with the one thing to do (no "HTTP 502", no "That isn't
    /// Eden Code. Check the address and port").
    func testEachProblemIsSaidInPlainWords() throws {
        for failure in failures {
            let problem = try XCTUnwrap(EdenCodeProblem(failure.error, online: true), failure.name)
            XCTAssertEqual(problem.title, failure.title, failure.name)
            XCTAssertEqual(problem.action, failure.action, failure.name)
            for words in [problem.title, problem.message] {
                XCTAssertFalse(words.contains("HTTP") || words.contains("port") || words.contains("Eden Secretary")
                               || words.contains("—") || words.isEmpty, "\(failure.name): \(words)")
            }
        }
        XCTAssertTrue(try XCTUnwrap(EdenCodeProblem(JarvisError.server(502, nil), online: true)).message.contains("relay"))
        XCTAssertEqual(EdenCodeProblem(JarvisError.server(500, "Couldn't read the usage meter."), online: true)?.text,
                       "Your Mac had a problem. Couldn't read the usage meter.")
        XCTAssertEqual(EdenCodeProblem(JarvisError.unavailable, online: true)?.title, "Your Mac can’t do that right now")
        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad"))
        XCTAssertEqual(EdenCodeProblem(decoding, online: true)?.title, "Your Mac’s answer didn’t make sense")
        // No network at all is this iPhone's, not the Mac's.
        XCTAssertEqual(EdenCodeProblem(JarvisError.timedOut, online: false)?.kind, .offline)
        // A request let go of as a screen went isn't a problem.
        XCTAssertNil(EdenCodeProblem(CancellationError(), online: true))
    }

    // MARK: - The list

    /// The list: the banner says what's wrong, the sessions it had stay, and the next poll that
    /// gets through clears it. A 401's button pairs again.
    func testTheListSaysWhatsWrongKeepsItsSessionsAndRecovers() async throws {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let mac = Recorder()
        store.use(testBackend: mac)
        await mac.setArchives(true, home: PhoneHome(sessions: [PhoneSummary(id: 5, title: "Fix it", project: "p", status: .working)]))
        await store.refreshHome()
        XCTAssertEqual(store.home.sessions.map(\.id), [5])
        for failure in failures {
            await mac.fail("home", with: failure.error)
            await store.refreshHome()
            XCTAssertEqual(store.issue?.title, failure.title, failure.name)
            XCTAssertEqual(store.issue?.action, failure.action, failure.name)
            XCTAssertTrue(store.loaded, "\(failure.name): the list still says it's loading")
            XCTAssertEqual(store.home.sessions.map(\.id), [5], "\(failure.name): the list went")
            await mac.fail("home", with: nil)
            await store.refreshHome()
            XCTAssertNil(store.issue, "\(failure.name): the banner stayed once the Mac answered")
            XCTAssertNil(store.problem, failure.name)
        }
        await mac.fail("home", with: JarvisError.unpaired)
        await store.refreshHome()
        store.recover()
        XCTAssertTrue(store.showPairing, "a 401's button doesn't pair again")
    }

    /// The Inbox says "Nothing waits on you" only when the Mac said so, not while it can't be
    /// reached (the store's banner says that, in the Inbox and the Queue too).
    func testTheInboxDoesntSayNothingWaitsWhileTheMacCantBeReached() async {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let mac = Recorder()
        store.use(testBackend: mac)
        await store.refreshHome()
        XCTAssertTrue(InboxView.saysNothingWaits(store))
        await mac.fail("home", with: JarvisError.unreachable("x"))
        await store.refreshHome()
        XCTAssertFalse(InboxView.saysNothingWaits(store), "it said nothing waits while the Mac can't be reached")
        await mac.fail("home", with: nil)
        await store.refreshHome()
        XCTAssertTrue(InboxView.saysNothingWaits(store))
    }

    /// The Mac asleep (its push said so): the line says it's asleep rather than broken, the
    /// working sessions are said to wait for it, the list stays, and its first answer ends it.
    func testTheMacAsleepIsSaidAsSuchAndItsFirstAnswerEndsIt() async throws {
        let fp = String(repeating: "6b", count: 32)
        MacSleepNotes.set(fp, asleep: false)
        MacSleepNotes.tell(fp, false)
        defer { MacSleepNotes.set(fp, asleep: false) }
        let pairing = Pairing(baseURL: try XCTUnwrap(URL(string: "https://127.0.0.1:9")), token: "t", macName: "MacBook Air",
                              pairedAt: Date(), fingerprint: fp)
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        store.select(pairing)
        defer { store.select(nil) }
        let mac = Recorder()
        store.use(testBackend: mac)
        await mac.setArchives(true, home: PhoneHome(sessions: [PhoneSummary(id: 5, title: "Fix it", project: "p", status: .working)]))
        await store.refreshHome()
        store.heard(sleepNotice: ["aps": ["content-available": 1], "eden_code": ["kind": "code_mac_sleep", "fp": fp]])
        await mac.fail("home", with: JarvisError.unreachable("asleep"))
        await store.refreshHome()
        XCTAssertEqual(store.link, .asleep)
        XCTAssertEqual(store.link.line(mac: pairing.macLabel), "Reconnecting… MacBook Air is asleep")
        XCTAssertEqual(store.pausedByAsleep.map(\.id), [5])
        XCTAssertEqual(store.home.sessions.map(\.id), [5])
        await mac.fail("home", with: nil)
        await store.refreshHome()
        XCTAssertNotEqual(store.link, .asleep, "the Mac answered and the line still says it's asleep")
        XCTAssertNil(store.issue)
    }

    // MARK: - A session

    /// A session that can't be had: its problem in plain words in place of "Opening the
    /// session…" (which shows only while there's none), and its entries once the Mac is back.
    func testASessionSaysWhatsWrongInsteadOfSpinningAndCarriesOn() async throws {
        for failure in failures {
            let mac = Recorder()
            await mac.setTranscript((1...3).map { PhoneEntry(i: $0, role: $0 == 1 ? .user : .assistant, text: "e\($0)") }, knowsTail: true)
            await mac.fail("session", with: failure.error)
            let model = SessionModel(id: 5, backend: mac)
            model.start()
            try await until("\(failure.name): no problem said") { model.problem != nil }
            XCTAssertTrue(model.problem?.hasPrefix(failure.title) ?? false, "\(failure.name): \(model.problem ?? "")")
            XCTAssertFalse(model.loaded)
            if failure.name == "unreachable" {
                // The Mac back: the long poll, trying again by itself, gets the entries.
                await mac.fail("session", with: nil)
                try await until("the session came once the Mac was back", timeout: 4) { model.loaded }
                XCTAssertNil(model.problem)
                XCTAssertEqual(model.entries.map(\.i), [1, 2, 3])
            }
            model.forget()
        }
    }

    /// A message that didn't go is back in the box, before what was typed while it failed.
    func testAMessageThatDidntGoIsPutBackWithWhatWasTypedSince() {
        XCTAssertEqual(SessionScreen.putBack("Run the tests", into: ""), "Run the tests")
        XCTAssertEqual(SessionScreen.putBack("Run the tests", into: "  "), "Run the tests")
        XCTAssertEqual(SessionScreen.putBack("Run the tests", into: "and then commit"), "Run the tests\nand then commit")
        XCTAssertEqual(SessionScreen.putBack("", into: "and then commit"), "and then commit")
    }

    // MARK: - A new task, Usage, the search

    /// A new task that didn't start says why (its words stay in the bar: NewTaskBar clears them
    /// only once it started).
    func testANewTaskThatDidntStartSaysWhy() async throws {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let mac = Recorder()
        store.use(testBackend: mac)
        store.newTask.project = "askeden"
        for failure in failures {
            await mac.fail("new", with: failure.error)
            let started = await store.newTask.start("Find out why Settings is slow", pictures: [], store: store)
            XCTAssertNil(started, failure.name)
            XCTAssertTrue(store.newTask.problem?.hasPrefix(failure.title) ?? false, "\(failure.name): \(store.newTask.problem ?? "")")
            XCTAssertFalse(store.newTask.starting, "\(failure.name): Start still says Starting")
        }
        await mac.fail("new", with: nil)
        let started = await store.newTask.start("Find out why Settings is slow", pictures: [], store: store)
        XCTAssertEqual(started, 1)
        XCTAssertNil(store.newTask.problem)
    }

    /// Usage that doesn't come says why, not "Asking your Mac…" for good; it comes on the next ask.
    func testUsageThatDoesntComeSaysWhy() async throws {
        let store = EdenCodeStore()
        store.syncLive = { _, _ in }
        let mac = Recorder()
        store.use(testBackend: mac)
        XCTAssertEqual(UsageSheet.waiting(issue: nil, problem: nil), "Asking your Mac…")
        for failure in failures {
            await mac.fail("usage", with: failure.error)
            await store.refreshUsage()
            let problem = try XCTUnwrap(store.usageProblem, failure.name)
            XCTAssertTrue(problem.hasPrefix(failure.title), "\(failure.name): \(problem)")
            XCTAssertEqual(UsageSheet.waiting(issue: nil, problem: problem), "Today’s usage didn’t come. \(problem) Pull down to try again.")
        }
        XCTAssertEqual(UsageSheet.waiting(issue: EdenCodeProblem(.unreachable, "Can’t reach your Mac", "", .retry), problem: nil),
                       "Can’t reach your Mac to see today’s usage. Pull down to try again.")
        await mac.fail("usage", with: nil)
        await store.refreshUsage()
        XCTAssertNil(store.usageProblem)
        XCTAssertNotNil(store.usage)
    }

    /// The search: the titles on this iPhone, with why (a 401 says pair again, not "can't
    /// reach"), and no "Searching…" left on.
    func testTheSearchSaysWhyAndStopsSearching() async throws {
        final class Mac: CodeSearching, @unchecked Sendable {
            var error: Error = JarvisError.unpaired
            func search(q: String, project: String?, limit: Int) async throws -> PhoneSearch { throw error }
        }
        let mac = Mac()
        let home = PhoneHome(sessions: [PhoneSummary(id: 5, title: "Fix share-sheet crash", project: "askeden", status: .working)])
        for (error, note) in [(JarvisError.unpaired, SearchResults.Note.unpaired), (.unreachable("x"), .offline), (.timedOut, .offline),
                              (.server(502, nil), .offline), (.notJarvis, .offline), (.unsupported, .olderMac)] {
            mac.error = error
            let search = SessionSearch(pause: .milliseconds(10), again: .milliseconds(10))
            search.online = { true }
            search.use(searching: mac)
            search.text = "share"
            try await until("\(error): still searching") { !search.searching && search.fallback != nil }
            let results = SearchResults.of(search, home: home)
            XCTAssertEqual(results.note, note, "\(error)")
            XCTAssertEqual(results.sessions.map(\.id), [5], "\(error): the titles here")
        }
        XCTAssertTrue(SearchNoteRow.words(.unpaired).hasPrefix("Your Mac doesn’t know this iPhone anymore"))
    }
}
