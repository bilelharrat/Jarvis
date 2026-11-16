import SwiftUI
import UIKit
import XCTest
@testable import EdenCode

/// What a keystroke costs (2026-11-10, the owner: the input lags, it must be buttery smooth).
/// The real screens, in a window of their own on the demo's sample data, typed into through the
/// text view's own keyboard input (insertText, as the keyboard does), with every body counted
/// (BodyCount): typing redraws the input bar's field, never the session screen, its header or
/// its transcript. Each test prints one "EDENSPEED" line with the counts and what each key
/// took to land on screen (insertText and the layout it starts): the main thread's own CPU
/// time (steady when the Mac is busy) and the clock's.
@MainActor
final class ComposerSpeedTests: XCTestCase {
    /// 40 characters, as the owner types them.
    static let forty = "Fix the share sheet crash on iPad please"

    private var window: UIWindow?

    override func tearDown() async throws {
        BodyCount.on = false
        // (The view goes with its window: a hidden window keeps its views, their tasks and their
        // stores' polls, which then drew during the next test and were counted there.)
        window?.rootViewController = nil
        window?.resignKey()
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    // MARK: - The session screen

    func testTypingInALongSessionRedrawsOnlyTheInputBar() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.open(session: 99)  // the demo's long session: 640 entries (DEBUG only)
        let field = try await show(SessionScreen(id: 99).environment(store))
        let (counts, times) = try await type(Self.forty, into: field)
        report("session", counts, times)
        XCTAssertEqual(Self.text(of: field), Self.forty)
        XCTAssertEqual(counts["SessionScreen", default: 0], 0, "the session screen redrew for keys")
        XCTAssertEqual(counts["TranscriptRows", default: 0], 0, "the transcript redrew for keys")
        XCTAssertEqual(counts["TranscriptRow", default: 0], 0, "transcript rows redrew for keys")
        // (The iPhone's chat, 2026-11-11: its rows the same.)
        XCTAssertEqual(counts["ChatRows", default: 0], 0, "the chat redrew for keys")
        XCTAssertEqual(counts["ChatRow", default: 0], 0, "the chat's rows redrew for keys")
        // The input bar itself: once, when the first letter turns Talk into Send (the iPhone's
        // input box, 5 A: PhoneComposer; the iPad's: EdenComposer). Its field takes the keys.
        XCTAssertLessThanOrEqual(counts["EdenComposer", default: 0] + counts["PhoneComposer", default: 0], 2, "the input bar redrew for keys")
        XCTAssertGreaterThan(counts["PhoneComposerField", default: 0] + counts["ComposerField", default: 0], 0, "the field never drew the keys")
    }

    /// Typing under a card that waits (the redesign's 4 A: the box stays under the card, its
    /// words the card's answer): the field takes the keys; the card, the box, the screen and
    /// the transcript stay as they are.
    func testTypingUnderACardRedrawsOnlyTheField() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        defer { store.endDemo() }
        store.open(session: 6)
        let field = try await show(SessionScreen(id: 6).environment(store))
        XCTAssertTrue(store.home.attention.contains { $0.taskID == 6 }, "no card waits on the session")
        let (counts, times) = try await type(Self.forty, into: field)
        report("card", counts, times)
        XCTAssertEqual(Self.text(of: field), Self.forty)
        XCTAssertEqual(counts["CompactAskCard", default: 0], 0, "the card redrew for keys")
        XCTAssertEqual(counts["SessionScreen", default: 0], 0, "the session screen redrew for keys")
        XCTAssertEqual(counts["ChatRows", default: 0], 0, "the chat redrew for keys")
        XCTAssertLessThanOrEqual(counts["PhoneComposer", default: 0], 2, "the input box redrew for keys")
        XCTAssertGreaterThan(counts["PhoneComposerField", default: 0], 0, "the field never drew the keys")
    }

    func testTypingInANewSessionRedrawsOnlyTheInputBar() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.startNew()
        let field = try await show(NewSessionScreen().environment(store))
        let (counts, times) = try await type(Self.forty, into: field)
        report("new", counts, times)
        XCTAssertEqual(Self.text(of: field), Self.forty)
        // Once: the starters go when the first letter comes.
        XCTAssertLessThanOrEqual(counts["NewSessionScreen", default: 0], 2, "the new-session screen redrew for keys")
        XCTAssertLessThanOrEqual(counts["EdenComposer", default: 0], 2, "the input bar redrew for keys")
    }

    /// Typing a new task on the iPhone's list (the redesign's 9 B): the field redraws, never
    /// the list or its rows, and the bar around the field once (the first letter brings Start).
    func testTypingANewTaskOnTheListRedrawsOnlyItsField() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        let field = try await show(NavigationStack { HomeScreen() }.environment(store))
        let (counts, times) = try await type(Self.forty, into: field)
        report("home", counts, times)
        XCTAssertEqual(Self.text(of: field), Self.forty)
        XCTAssertEqual(counts["HomeScreen", default: 0], 0, "the home screen redrew for keys")
        XCTAssertEqual(counts["HomeList", default: 0], 0, "the list redrew for keys")
        XCTAssertEqual(counts["HomeRow", default: 0], 0, "the list's rows redrew for keys")
        XCTAssertEqual(counts["HomeHeader", default: 0], 0, "the header redrew for keys")
        XCTAssertLessThanOrEqual(counts["NewTaskBar", default: 0], 2, "the new-session bar redrew for keys")
    }

    /// The home poll (every 5 s) mostly brings the same sessions: the list's rows stay as they
    /// are (a working one's time counts up by itself, drawn by the system).
    func testTheHomePollLeavesTheListsRowsAlone() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        _ = try await show(NavigationStack { HomeScreen() }.environment(store))
        BodyCount.reset()
        BodyCount.on = true
        var times: [Timing] = []
        for _ in 0..<5 {
            let timing = Timing.start()
            await store.refreshAll()
            window?.layoutIfNeeded()
            times.append(timing.stop())
            try await Task.sleep(for: .milliseconds(150))
        }
        BodyCount.on = false
        report("home-poll", BodyCount.counts, times)
        XCTAssertEqual(BodyCount.count("HomeRow"), 0, "rows redrew for a poll that brought nothing new")
        XCTAssertEqual(BodyCount.count("NewTaskField"), 0, "the new task's field redrew for a poll")
    }

    /// The draft says blank exactly when `trimmed.isEmpty` did, and only the first letter and
    /// the last one going tell the bar (what it reads); every other key tells only the field.
    func testTheDraftTellsTheBarOnlyWhenItTurnsBlankOrNot() {
        for text in ["", " ", "\n\t ", " a", "a", "\u{00A0}", "  hello  ", "\n\nx\n"] {
            XCTAssertEqual(ComposerDraft.isBlank(text), text.trimmed.isEmpty, text.debugDescription)
        }
        final class Flag: @unchecked Sendable { var moved = false }
        let draft = ComposerDraft()
        let flag = Flag()
        func watch() {
            flag.moved = false
            withObservationTracking { _ = draft.blank } onChange: { flag.moved = true }
        }
        watch()
        draft.text = "F"
        XCTAssertTrue(flag.moved)  // the first letter: Talk becomes Send
        watch()
        draft.text = "Fi"
        draft.text = "Fix "
        XCTAssertFalse(flag.moved)  // more letters: the bar is left alone
        watch()
        draft.text = "  "
        XCTAssertTrue(flag.moved)  // back to blank
        XCTAssertTrue(draft.blank)
    }

    /// Typing a search in the sessions drawer: the field and the results redraw, the drawer
    /// around them (its list, the Inbox and Queue, the Mac) once, when the first letter comes.
    func testTypingASearchRedrawsTheSearchNotTheDrawer() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        let field = try await show(SessionDrawer().environment(store).frame(width: 320))
        let (counts, times) = try await type("share sheet", into: field)
        report("drawer", counts, times)
        XCTAssertEqual(Self.text(of: field), "share sheet")
        XCTAssertLessThanOrEqual(counts["SessionDrawer", default: 0], 2, "the drawer redrew for keys")
        XCTAssertEqual(counts["DrawerRow", default: 0], 0, "the drawer's rows redrew for keys")
    }

    /// Typing in the iPhone's full-screen search (2 A): the keys redraw its field; the screen
    /// and the results once each when the first letter comes (the recent sessions give way),
    /// the results once more for "Searching…", and never a row; once the typing pauses, the
    /// results follow the words and the Mac's answer.
    func testTypingInTheFullScreenSearchRedrawsOnlyItsField() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.search.online = { true }
        // (A pause no key outlasts, however busy the Mac running the tests is: what's counted
        // is the keys' own redraws.)
        store.search.pause = .seconds(10)
        store.openSearch()
        let field = try await show(SearchScreen().environment(store))
        guard let input = field as? UIKeyInput else { throw XCTSkip("not a text input") }
        BodyCount.reset()
        BodyCount.on = true
        var times: [Timing] = []
        for character in "share sheet" {
            let timing = Timing.start()
            input.insertText(String(character))
            window?.layoutIfNeeded()
            times.append(timing.stop())
            try await Task.sleep(for: .milliseconds(40))
        }
        let keys = BodyCount.counts
        BodyCount.on = false
        report("search", keys, times)
        XCTAssertEqual(Self.text(of: field), "share sheet")
        XCTAssertLessThanOrEqual(keys["SearchScreen", default: 0], 2, "the search screen redrew for keys")
        XCTAssertLessThanOrEqual(keys["SearchFoundList", default: 0], 3, "the results redrew for keys")
        XCTAssertLessThanOrEqual(keys["FoundRow", default: 0], 2, "result rows redrew for keys")
        XCTAssertEqual(store.search.words, "s")  // the first letter's, until the typing pauses
        // The pause (here: the Search key): the demo's answer for the words.
        store.search.submit()
        for _ in 0..<100 where store.search.answer?.q != "share sheet" || store.search.searching {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(store.search.words, "share sheet")
        XCTAssertEqual(store.search.answer?.q, "share sheet")
    }

    /// The floor: a bare SwiftUI text field of the same kind (vertical, up to 6 lines) on its
    /// own, typed into the same way. What the input bar costs above this is its own.
    func testABareTextFieldForComparison() async throws {
        struct Bare: View {
            @State private var text = ""
            var body: some View {
                VStack {
                    Spacer()
                    TextField("", text: $text, axis: .vertical).lineLimit(1...6).padding()
                }
            }
        }
        let field = try await show(Bare())
        let (counts, times) = try await type(Self.forty, into: field)
        report("bare", counts, times)
        XCTAssertEqual(Self.text(of: field), Self.forty)
    }

    /// The home poll (every 5 s while the app is in front) brings the same sessions most of
    /// the time: the session screen, and its transcript, stay as they are while the owner
    /// types (each of those redraws was a hitch under the keys).
    func testTheHomePollLeavesAnUnchangedSessionAlone() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.open(session: 99)
        _ = try await show(SessionScreen(id: 99).environment(store))
        BodyCount.reset()
        BodyCount.on = true
        var times: [Timing] = []
        for _ in 0..<5 {
            let timing = Timing.start()
            await store.refreshAll()
            window?.layoutIfNeeded()
            times.append(timing.stop())
            try await Task.sleep(for: .milliseconds(150))
        }
        BodyCount.on = false
        report("poll", BodyCount.counts, times)
        XCTAssertEqual(BodyCount.count("SessionScreen"), 0, "the session screen redrew for a poll that brought nothing new")
        XCTAssertEqual(BodyCount.count("EdenComposer") + BodyCount.count("PhoneComposer"), 0, "the input bar redrew for a poll that brought nothing new")
    }

    /// What a streamed reply costs the main thread while the owner types: each answer of the
    /// long poll brings the whole reply so far, and the live bubble draws it again. Each one is
    /// drawn at once here (showLive: the screen draws them at most every liveEvery), so this is
    /// what one drawing of a growing reply costs (build 11: 9–11 ms on a long reply).
    func testAStreamedReplysUpdatesCostLittle() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.open(session: 99)
        _ = try await show(SessionScreen(id: 99).environment(store))
        let model = try XCTUnwrap(store.sessionModel(99))
        let words = (1...700).map { $0 % 9 == 0 ? "**word\($0)**" : $0 % 13 == 0 ? "`code\($0)`" : "word\($0)" }
        var view = PhoneView(id: 99)
        view.status = .done
        view.title = "A long session"
        BodyCount.reset()
        BodyCount.on = true
        var times: [Timing] = []
        // (A new paragraph every 100 words, as a reply grows. It used to make every word a
        // paragraph of its own at each hundredth, and one paragraph again at the next update.)
        func reply(_ count: Int) -> String {
            stride(from: 0, to: count, by: 100).map { words[$0..<min(count, $0 + 100)].joined(separator: " ") }.joined(separator: "\n\n")
        }
        for step in stride(from: 20, through: words.count, by: 20) {
            view.live = reply(step)
            view.v = "live-\(step)"
            let timing = Timing.start()
            model.apply(view)
            model.showLive()
            window?.layoutIfNeeded()
            times.append(timing.stop())
            try await Task.sleep(for: .milliseconds(30))
        }
        BodyCount.on = false
        report("stream", BodyCount.counts, times)
        XCTAssertEqual(BodyCount.count("SessionScreen"), 0, "the session screen redrew for streamed words")
        XCTAssertEqual(BodyCount.count("TranscriptRow"), 0, "transcript rows redrew for streamed words")
        XCTAssertEqual(BodyCount.count("ChatRow"), 0, "the chat's rows redrew for streamed words")
        XCTAssertGreaterThanOrEqual(BodyCount.count("LiveReply"), times.count, "the reply wasn't drawn for each update")
        // A drawing costs about the same at 700 words as at 100: only the paragraph being
        // written is read and laid out again. (Build 11 read and laid out all of it, so its
        // cost grew with the reply. A ratio, so a busy Mac running the simulator doesn't decide.)
        func median(_ part: ArraySlice<Timing>) -> Double { part.map(\.cpu).sorted()[part.count / 2] }
        let early = median(times.prefix(10)), late = median(times.suffix(10))
        let line = String(format: "EDENSPEED stream-growth early(20-200 words) median=%.2fms late(520-700 words) median=%.2fms ratio=%.2f",
                          early, late, late / max(early, 0.01))
        print(line)
        add(XCTAttachment(string: line))
        XCTAssertLessThan(late, early * 1.6 + 0.5, "a drawing costs more as the reply grows: \(line)")
    }

    // MARK: - Helpers

    /// The view in a window of its own over the app's, settled, its field focused.
    private func show(_ view: some View) async throws -> UIView {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        // The keyboard up and the list scrolled to the newest for it (SessionScreen does that
        // on keyboardDidShow): on a busy Mac that came during the counting, as a scroll phase
        // that redrew the screen (2026-11-11: "__scrollPhase changed" under a load of 600).
        // (Listened for from before the screen shows: a screen that takes the keyboard itself,
        // the full-screen search, has it up before its field is asked.)
        let keyboard = Task { @MainActor in
            for await _ in NotificationCenter.default.notifications(named: UIResponder.keyboardDidShowNotification) { return true }
            return false
        }
        try await Task.sleep(for: .milliseconds(50))  // (listening before anything asks for it)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        self.window = window
        try await Task.sleep(for: .milliseconds(1200))  // the first answer, the transcript laid out
        let field = try XCTUnwrap(Self.field(in: window), "no text field on screen")
        XCTAssertTrue(field.becomeFirstResponder())
        let timeout = Task { try await Task.sleep(for: .seconds(6)); keyboard.cancel() }
        let shown = await keyboard.value
        timeout.cancel()
        // (No keyboard, as with a hardware keyboard on the simulator: the counting would measure
        // the state this waits to avoid, and pass for the wrong reason.)
        guard shown else { throw XCTSkip("the on-screen keyboard didn't show (a hardware keyboard is connected?)") }
        try await Task.sleep(for: .milliseconds(900))  // the bar focused, the scroll to the newest done
        return field
    }

    /// Types each character as the keyboard does, timing each until it's laid out, then lets
    /// whatever it set off finish before the next. The bodies counted are only the keys'.
    private func type(_ text: String, into field: UIView) async throws -> ([String: Int], [Timing]) {
        guard let input = field as? UIKeyInput else { throw XCTSkip("not a text input") }
        BodyCount.reset()
        BodyCount.on = true
        var times: [Timing] = []
        for character in text {
            let timing = Timing.start()
            input.insertText(String(character))
            window?.layoutIfNeeded()
            times.append(timing.stop())
            try await Task.sleep(for: .milliseconds(40))
        }
        try await Task.sleep(for: .milliseconds(300))
        BodyCount.on = false
        return (BodyCount.counts, times)
    }

    /// One key (or poll): the main thread's CPU time and the clock's, in milliseconds.
    struct Timing {
        var cpu: Double
        var wall: Double
        private var startCPU: UInt64 = 0
        private var startWall: CFTimeInterval = 0

        static func start() -> Timing {
            Timing(cpu: 0, wall: 0, startCPU: clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID), startWall: CACurrentMediaTime())
        }

        func stop() -> Timing {
            Timing(cpu: Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - startCPU) / 1_000_000,
                   wall: (CACurrentMediaTime() - startWall) * 1000)
        }
    }

    private func report(_ name: String, _ counts: [String: Int], _ times: [Timing]) {
        func stats(_ values: [Double]) -> (median: Double, p95: Double, total: Double) {
            let sorted = values.sorted()
            return (sorted[sorted.count / 2], sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))], values.reduce(0, +))
        }
        let cpu = stats(times.map(\.cpu)), wall = stats(times.map(\.wall))
        let bodies = counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        let line = String(format: "EDENSPEED %@ keys=%d cpu median=%.2fms p95=%.2fms total=%.1fms | clock median=%.2fms p95=%.2fms total=%.1fms | bodies: %@",
                          name, times.count, cpu.median, cpu.p95, cpu.total, wall.median, wall.p95, wall.total, bodies)
        print(line)
        let attachment = XCTAttachment(string: line)
        attachment.name = "EDENSPEED \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    static func field(in view: UIView) -> UIView? {
        if (view is UITextView || view is UITextField), !view.isHidden, view.window != nil { return view }
        for sub in view.subviews {
            if let found = field(in: sub) { return found }
        }
        return nil
    }

    static func text(of field: UIView) -> String? {
        (field as? UITextView)?.text ?? (field as? UITextField)?.text
    }
}

/// What a transcript's list costs when it's drawn again (a new entry, a receipt, the turn
/// ending): only the rows that changed are drawn again. Build 12's rows held their row's enum
/// (ChatRow.Kind, SessionModel.Row), which iOS 27 never compares the same, so a new entry drew
/// every row near the screen again; each row now holds its box (Kept), the same while its row
/// is. The same measure runs on a copy of build 12's rows, to show it catches that.
@MainActor
final class TranscriptSpeedTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        BodyCount.on = false
        window?.rootViewController = nil
        window?.resignKey()
        window?.isHidden = true
        window = nil
        try await super.tearDown()
    }

    private func show(_ view: some View) async throws {
        window?.rootViewController = nil
        window?.isHidden = true
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        self.window = window
        try await Task.sleep(for: .milliseconds(1200))  // the first answer, the rows laid out
    }

    /// One more entry at the end, as the long poll brings it; the rows drawn meanwhile.
    private func newEntry(_ model: SessionModel, counting name: String) async throws -> Int {
        BodyCount.reset()
        BodyCount.on = true
        let i = (model.entries.last?.i ?? 0) + 1
        var next = model.view
        next.entries = [PhoneEntry(i: i, role: .user, text: "One more thing: run the linter too.", at: Date())]
        next.next = i
        next.v = "speed-\(i)"
        model.apply(next)
        window?.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        BodyCount.on = false
        XCTAssertEqual(model.entries.last?.i, i)
        return BodyCount.count(name)
    }

    private func report(_ line: String) {
        print("EDENSPEED " + line)
        let attachment = XCTAttachment(string: line)
        attachment.name = "EDENSPEED"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testANewEntryDrawsOnlyItsOwnRow() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.open(session: 99)  // the demo's long session: 640 entries (DEBUG only)
        try await show(SessionScreen(id: 99).environment(store))
        let model = try XCTUnwrap(store.sessionModel(99))
        XCTAssertTrue(model.loaded)
        XCTAssertGreaterThan(model.chatKept.count, 20)

        // The iPhone's chat.
        let chat = try await newEntry(model, counting: "ChatRow")
        // The iPad's rows (TranscriptRows), on the same session.
        try await show(KeptRowsList(model: model).environment(store))
        let rows = try await newEntry(model, counting: "TranscriptRow")
        // Build 12's chat rows, each holding its ChatRow: the measure catches what they drew.
        BodyCount.reset()
        BodyCount.on = true
        try await show(BuildTwelveChatRows(model: model))
        let made = BodyCount.count("BuildTwelveChatRow")
        let before = try await newEntry(model, counting: "BuildTwelveChatRow")
        report("transcript new-entry chat-rows=\(chat) ipad-rows=\(rows) build12-chat-rows=\(before) (of \(made) made)")
        XCTAssertGreaterThan(before, 5, "build 12's rows weren't drawn again: the measure can't tell")
        XCTAssertLessThanOrEqual(chat, 2, "a new entry drew \(chat) of the chat's rows")
        XCTAssertLessThanOrEqual(rows, 2, "a new entry drew \(rows) of the iPad's rows")
    }

    /// A row that changed (the turn's receipt came) is drawn again; the rest keep their boxes.
    func testARowThatChangesGetsANewBoxAndTheRestKeepTheirs() {
        let entries = (1...6).map { PhoneEntry(i: $0, role: $0 % 2 == 1 ? .user : .assistant, text: "e\($0)") }
        let rows = SessionModel.rows(entries)
        let kept = Kept.keep(rows, from: [])
        let same = Kept.keep(rows, from: kept)
        XCTAssertTrue(Kept.same(kept, same))
        var changed = entries
        changed[3].text = "e4, edited"
        let again = Kept.keep(SessionModel.rows(changed), from: kept)
        XCTAssertEqual(zip(kept, again).map { $0 === $1 }, [true, true, true, false, true, true])
        XCTAssertEqual(again[3].value, SessionModel.rows(changed)[3])
    }
}

/// The iPad's rows of a session, as SessionScreen lays them out.
private struct KeptRowsList: View {
    let model: SessionModel

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                TranscriptRows(rows: model.shownKept, inner: 600, filesChanged: 0, session: model.id)
            }
            .padding(.horizontal, 20)
        }
        .defaultScrollAnchor(.bottom)
    }
}

/// Build 12's chat rows, as they were: each row's view held its ChatRow (and so its enum).
private struct BuildTwelveChatRows: View {
    let model: SessionModel

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(model.chatRows) { row in
                    BuildTwelveChatRow(row: row, inner: 360, session: model.id)
                        .padding(.top, row.top)
                        .id(row.id)
                }
            }
            .padding(.horizontal, 20)
        }
        .defaultScrollAnchor(.bottom)
    }
}

private struct BuildTwelveChatRow: View {
    let row: ChatRow
    let inner: CGFloat
    let session: Int

    var body: some View {
        let _ = BodyCount.tick("BuildTwelveChatRow")
        switch row.kind {
        case .user(let entry), .reply(let entry), .note(let entry), .artifact(let entry):
            Text(entry.text).frame(maxWidth: inner, alignment: .leading)
        case .work(let work):
            Text("Worked · \(work.steps) steps")
        case .receipt(let turn):
            Text(turn.receipt.text)
        }
    }
}
