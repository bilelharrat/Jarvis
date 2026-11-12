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

    /// The app's words grow with Dynamic Type up to AX3 and no further, where RootView stops
    /// the text size: Font.eden read the phone's setting past it, so at AX4 and AX5 its words
    /// were drawn bigger than the app's own text styles, and cut.
    func testTheAppsWordsStopGrowingAtAX3() {
        XCTAssertEqual(EdenType.scaled(17, at: .large), 17, accuracy: 0.01)
        let ax2 = EdenType.scaled(17, at: .accessibilityLarge)
        let ax3 = EdenType.scaled(17, at: .accessibilityExtraLarge)
        XCTAssertGreaterThan(ax2, 17)
        XCTAssertGreaterThan(ax3, ax2)
        XCTAssertEqual(EdenType.scaled(17, at: .accessibilityExtraExtraLarge), ax3, accuracy: 0.01)
        XCTAssertEqual(EdenType.scaled(17, at: .accessibilityExtraExtraExtraLarge), ax3, accuracy: 0.01)
        XCTAssertEqual(EdenType.largest, .accessibilityExtraLarge)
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
