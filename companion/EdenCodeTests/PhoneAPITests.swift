import SwiftUI
import UIKit
import XCTest
@testable import EdenCode

/// The phone API's answers as the Mac sends them (features/code_phone.py and
/// _code_phone_routes.py), decoded leniently; the long poll's bookkeeping; what each composer
/// action calls; and the small rules the screens rely on.
final class PhoneAPITests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try LiveBackend.decode(T.self, Data(json.utf8))
    }

    func testHomeGroupsSessionsAndReadsCardsAndThePin() throws {
        let home = try decode(PhoneHome.self, """
        {"sessions": [
          {"id": 5, "title": "Fix share-sheet crash", "project": "site", "status": "working", "mode": "ask",
           "mode_label": "Manual", "model": "Opus 5.5", "cost_usd": 1.5, "updated_at": "2026-10-16T10:00:00"},
          {"id": 6, "title": "", "project": "site", "status": "needs_you", "mode": "edits", "cost_usd": null},
          {"id": "7", "title": "Chat list", "project": "messenger", "status": "weird"},
          {"title": "no id"}
        ],
         "attention": [{"id": "c1", "question": "Run a command?", "detail": "$ npm test", "choices": [
            {"id": "allow", "label": "Allow"}, {"id": "deny", "label": "Deny"}], "source": "code", "task_id": 6,
            "mac_only": false, "tool": "Bash", "face_id": true},
           {"id": "c2", "question": "Land it?", "choices": [{"id": "allow", "label": "Land"}, {"id": "deny", "label": "No"}],
            "task_id": 5, "mac_only": true, "copy": "fix-share"}],
         "pinned": {"id": 5, "title": "Fix share-sheet crash", "at": 1760600000000},
         "exterminator": [{"id": "r1", "project": "site", "state": "running", "round": 2, "rounds": 3, "step": "fix",
            "spent": 1.5, "spend_cap": 10, "task_id": 9, "found": 4, "fixed": 1, "open": 3, "landed": false}]}
        """)
        XCTAssertEqual(home.sessions.map(\.id), [5, 6, 7])  // the one without an id is skipped
        XCTAssertEqual(home.sessions[1].title, "site")  // no title: its project
        XCTAssertEqual(home.sessions[1].modeLabel, "Accept edits")
        XCTAssertEqual(home.sessions[2].status, .unknown)
        XCTAssertNotNil(home.sessions[0].updatedAt)
        XCTAssertEqual(home.byProject.map(\.project), ["site", "messenger"])
        XCTAssertEqual(home.attention.count, 2)
        XCTAssertTrue(home.attention[0].faceID)
        XCTAssertEqual(home.attention[0].tool, "Bash")
        XCTAssertTrue(home.attention[1].macOnly)
        XCTAssertEqual(home.attention[1].copy, "fix-share")
        XCTAssertEqual(home.pinned?.id, 5)
        XCTAssertEqual(home.needsYouCount, 2)
        XCTAssertEqual(home.exterminator.first?.line, "Round 2 of 3 · fix · 4 found, 1 fixed · $1.50 of $10.00")
    }

    func testFaceIDIsAskedForCommandsAndStandingAnswersOnly() throws {
        let card = try decode(PhoneCard.self, """
        {"id": "c3", "question": "Fetch a page?", "task_id": 5, "tool": "WebFetch", "face_id": false,
         "choices": [{"id": "allow", "label": "Allow"}, {"id": "always", "label": "Always allow"}, {"id": "deny", "label": "Deny"}]}
        """)
        let allow = card.approval.choices[0], always = card.approval.choices[1], deny = card.approval.choices[2]
        XCTAssertFalse(card.needsFaceID(allow))
        XCTAssertTrue(card.needsFaceID(always))
        XCTAssertFalse(card.needsFaceID(deny))
        XCTAssertEqual(card.noChoice.id, "deny")
        XCTAssertEqual(card.yesChoices.map(\.id), ["allow", "always"])
        // An older Mac that doesn't say: a Bash card still asks.
        let older = try decode(PhoneCard.self, #"{"id": "c4", "question": "Run?", "tool": "Bash", "choices": []}"#)
        XCTAssertTrue(older.needsFaceID(older.approval.primary))
    }

    func testOptionsDefaultToThePhonesTwoModes() throws {
        let options = try decode(PhoneOptions.self, """
        {"models": [{"ref": "claude:opus", "name": "Opus 5.5", "group": "Claude", "needs_key": false},
                    {"ref": "gemini:pro", "name": "Gemini", "needs_key": true}, {"name": "no ref"}],
         "projects": [{"name": "site", "branch": "main", "running": 2}],
         "defaults": {"model": "claude:opus", "mode": "edits"}}
        """)
        XCTAssertEqual(options.models.map(\.ref), ["claude:opus", "gemini:pro"])
        XCTAssertTrue(options.models[1].needsKey)
        XCTAssertEqual(options.modes.map(\.id), ["ask", "edits"])  // none sent: the phone's own
        XCTAssertEqual(options.defaultMode, "edits")
        XCTAssertEqual(options.projects.first?.running, 2)
        XCTAssertEqual(options.modelName("claude:opus"), "Opus 5.5")
    }

    func testTheLongPollAppendsNewEntriesAndReplacesChangedOnes() async throws {
        let first = try decode(PhoneView.self, """
        {"id": 5, "title": "Fix it", "project": "site", "status": "working", "doing": "Running tests", "mode": "ask",
         "mode_label": "Manual", "model": "claude:opus", "model_label": "Opus 5.5", "live": "", "todos": [{"text": "a", "done": true}],
         "cards": [], "copy": null, "next": 2, "seen": 10, "v": "abc",
         "entries": [{"i": 1, "role": "user", "text": "fix it", "at": ""}, {"i": 2, "role": "tool", "text": "Bash npm test running…"}],
         "changed": [], "more": false}
        """)
        let later = try decode(PhoneView.self, """
        {"id": 5, "status": "done", "next": 3, "seen": 20, "v": "def", "live": "",
         "entries": [{"i": 3, "role": "assistant", "text": "Done."}],
         "changed": [{"i": 2, "role": "tool", "text": "Bash npm test → 41 passed"}]}
        """)
        let model = await SessionModel(id: 5, backend: Recorder())
        await model.apply(first)
        await model.apply(later)
        let entries = await model.entries
        XCTAssertEqual(entries.map(\.i), [1, 2, 3])
        XCTAssertEqual(entries[1].text, "Bash npm test → 41 passed")
        let view = await model.view
        let cursor = await model.cursor
        XCTAssertEqual(cursor.next, 3)
        XCTAssertEqual(cursor.seen, 20)
        XCTAssertEqual(cursor.v, "def")
        XCTAssertTrue(view.entries.isEmpty)  // kept in entries, not twice
        let rows = await model.shownRows
        XCTAssertEqual(rows.map(\.id), ["u1", "s2", "r3"])  // worked out when the entries came
        let line = await model.statusLine
        XCTAssertEqual(line, "Finished")
    }

    func testRowsGroupStepsBetweenTheWords() {
        let rows = SessionModel.rows([
            PhoneEntry(i: 1, role: .user, text: "go"),
            PhoneEntry(i: 2, role: .tool, text: "Read a.py"),
            PhoneEntry(i: 3, role: .tool, text: "Edited 2 files"),
            PhoneEntry(i: 4, role: .assistant, text: "Done"),
            PhoneEntry(i: 5, role: .note, text: "Proof · …"),
        ])
        XCTAssertEqual(rows.map(\.id), ["u1", "s2", "r4", "n5"])
        if case .steps(let steps) = rows[1] { XCTAssertEqual(steps.count, 2) } else { XCTFail("steps") }
        XCTAssertEqual(PhoneEntry(i: 9, role: .tool, text: "Read share.js\n  12 lines").stepLine, "Read share.js")
    }

    func testTheComposerSendsSteersOrQueues() async throws {
        let recorder = Recorder()
        let model = await SessionModel(id: 5, backend: recorder)
        var view = PhoneView(id: 5)
        view.status = .working
        await model.apply(view)
        let steered = await model.send("use the other API", steer: true)
        let queued = await model.send("then the docs", steer: false)
        let blank = await model.send("   ", steer: false)
        XCTAssertTrue(steered && queued)
        XCTAssertFalse(blank)
        let calls = await recorder.calls
        XCTAssertEqual(calls, ["steer 5 use the other API", "send 5 then the docs"])
        // Not working: a steer is just a message.
        view.status = .done
        await model.apply(view)
        _ = await model.send("again", steer: true)
        let after = await recorder.calls
        XCTAssertEqual(after.last, "send 5 again")
    }

    func testChangesNumberLinesForComments() throws {
        let changes = try decode(PhoneChanges.self, """
        {"id": 5, "view": "turn", "git": true, "files": [{"path": "a.py", "status": "M", "binary": false, "sensitive": false,
          "added": 2, "removed": 1, "omitted": false, "hunks": [{"id": "h1", "n": 1, "old_start": 4, "old_count": 3,
          "new_start": 4, "new_count": 4, "header": "", "where": "def f", "line": 5,
          "lines": [[" ", "a"], ["-", "b"], ["+", "B"], ["+", "C"], ["\\\\", "No newline"], [" ", "d"]], "cut": 0, "kept": false}]}],
         "totals": {"files": 1, "added": 2, "removed": 1, "hunks": 1}}
        """)
        let lines = changes.files[0].hunks[0].lines
        XCTAssertEqual(lines.map(\.number), [4, 5, 5, 6, 7])
        XCTAssertEqual(lines.map(\.kind), [.context, .removed, .added, .added, .context])
        XCTAssertEqual(changes.unkeptHunks, ["h1"])
        XCTAssertEqual(changes.totalHunks, 1)
        let comment = PhoneComment(path: "a.py", line: lines[1].number, side: "o", excerpt: "b", text: "keep it")
        XCTAssertEqual(comment.json, ["path": "a.py", "line": 5, "side": "o", "excerpt": "b", "text": "keep it"])
        let plain = PhoneComment(path: "a.py", line: 6, side: nil, excerpt: "C", text: "why?")
        XCTAssertNil(plain.json["side"])
    }

    func testReceiptsBecomeTheGrid() throws {
        let receipts = try decode(PhoneReceipts.self, """
        {"id": 5, "receipts": [{"i": 7, "at": "", "text": "Proof · …", "receipt": {
          "files": ["a.py", "b.py"], "file_count": 2, "risk": "medium", "why": "it changed code and ran no tests",
          "tests": {"passed": true, "passed_count": 41, "state": "passed"},
          "integrity": {"lines": [{"text": "7 of 9 mutants caught"}]},
          "check": {"status": "ok", "text": "Looks right"},
          "security": {"findings": []},
          "guardrails": [{"action": "flagged", "count": 1}],
          "assumptions": [{"question": "Use v2?", "risk": "low", "state": "open"}]}}]}
        """)
        let receipt = try XCTUnwrap(receipts.receipts.first)
        XCTAssertEqual(receipt.riskLabel, "Medium risk")
        XCTAssertEqual(receipt.fileCount, 2)
        XCTAssertEqual(receipt.rows.map(\.text), ["41 tests passed", "7 of 9 mutants caught", "Checked after the turn",
                                                  "Security scan clean", "Guardrails held", "1 assumption"])
        let failing = PhoneReceipt.rows(["tests": ["state": "failed", "failed_count": 3]])
        XCTAssertEqual(failing.first, PhoneReceipt.Row(mark: .bad, text: "3 tests failed"))
        XCTAssertEqual(PhoneReceipt.rows([:]).first?.text, "No tests run")
    }

    func testTodosUsageAndOK() throws {
        let todos = try decode(PhoneTodos.self, """
        {"cards": [{"id": "t1", "project": "site", "title": "Dark mode", "mode": "edits", "state": "todo", "task_id": null},
                   {"id": "t2", "project": "site", "title": "Build", "mode": "auto", "state": "todo"},
                   {"id": "t3", "project": "app", "title": "Chat", "state": "started", "task_id": 4}], "queues": {}}
        """)
        XCTAssertEqual(todos.byProject.map(\.project), ["site", "app"])
        XCTAssertFalse(todos.cards[0].startsOnMacOnly)
        XCTAssertTrue(todos.cards[1].startsOnMacOnly)
        XCTAssertEqual(todos.cards[2].taskID, 4)
        XCTAssertFalse(todos.cards[2].waiting)
        let usage = try decode(PhoneUsage.self, """
        {"today": 3.25, "day_cap": 20, "recent": [{"day": "2026-10-15", "total": 1.0, "turns": 2}, {"day": "2026-10-16", "total": 3.25}],
         "by_project": [], "windows": [{"kind": "seven_day", "utilization": 0.61}, {"kind": "five_hour", "percent": 42}]}
        """)
        XCTAssertEqual(usage.fiveHour?.percent, 42)
        XCTAssertEqual(usage.windows[0].percent ?? 0, 61, accuracy: 0.001)
        XCTAssertEqual(usage.week, 4.25, accuracy: 0.001)
        let ok = try decode(PhoneOK.self, #"{"ok": true, "id": 42}"#)
        XCTAssertEqual(ok.id, 42)
        XCTAssertTrue(try decode(PhoneOK.self, "{}").ok)
    }

    func testTheOffSwitchAndErrorsComeInTheOwnersWords() {
        let off = Data(#"{"error": "Turn on Eden Code on your phone in Eden Code › More › Hand off to phone first.", "off": true}"#.utf8)
        XCTAssertThrowsError(try JarvisAPI.check(status: 403, data: off)) { error in
            guard case JarvisError.rejected(let message) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(message.contains("Hand off to phone"))
        }
        XCTAssertThrowsError(try JarvisAPI.check(status: 404, data: Data(#"{"error": "No such session."}"#.utf8))) { error in
            XCTAssertEqual(error as? JarvisError, .gone("No such session."))
        }
        XCTAssertThrowsError(try LiveBackend.decode(PhoneHome.self, Data("<html>".utf8))) { error in
            XCTAssertEqual(error as? JarvisError, .notJarvis)
        }
    }

    func testMacsAreAddedReplacedAndRemoved() {
        let a = Pairing(baseURL: URL(string: "https://a.local:8765")!, token: "t1", pairedAt: Date(), fingerprint: String(repeating: "a", count: 64))
        var a2 = a
        a2.token = "t2"
        a2.baseURL = URL(string: "https://192.168.1.2:8765")!
        let b = Pairing(baseURL: URL(string: "https://b.local:8765")!, token: "t3", pairedAt: Date(), fingerprint: String(repeating: "b", count: 64))
        var macs = MacStore.adding(a, to: [])
        macs = MacStore.adding(b, to: macs)
        macs = MacStore.adding(a2, to: macs)  // the same certificate: replaced, in place
        XCTAssertEqual(macs.map(\.token), ["t2", "t3"])
        XCTAssertEqual(MacStore.removing(b, from: macs).map(\.token), ["t2"])
        XCTAssertEqual(MacStore.key(a), String(repeating: "a", count: 64))
    }

    @MainActor
    func testWordsForTheInbox() {
        let approval = PhoneCard(approval: Approval(id: "1", question: "Run?"))
        var question = Approval(id: "2", question: "Which?")
        question.askKind = "question"
        let asked = PhoneCard(approval: question)
        XCTAssertEqual(InboxView.summary([approval, asked]), "An approval and a question")
        XCTAssertEqual(InboxView.summary([approval, approval]), "2 approvals")
        XCTAssertEqual(InboxView.summary([asked]), "A question")
    }

    func testSpokenTextDropsMarksAndPaths() {
        XCTAssertEqual(Speaker.spoken("**Done.** Fixed `web/chat/share.js`\n\nAll good"), "Done. Fixed share.js. All good")
        let file = PhoneChanges.File(path: "web/a.js", added: 1, removed: 1, hunks: [
            PhoneChanges.Hunk(id: "h", n: 1, newStart: 3, lines: PhoneChanges.Line.number([["-", "x = 1"], ["+", "x = 2"]], oldStart: 3, newStart: 3)),
        ])
        XCTAssertEqual(Speaker.spoken(file: file), "In a.js, 1 added, 1 removed. Change 1, line 3. removed: x = 1. added: x = 2")
    }

    // MARK: - The G design (drawer navigation, 2026-10-16)

    private func card(_ id: String, task: Int?, question: Bool = false, choices: [ApprovalChoice] = Approval.defaultChoices,
                      faceID: Bool = false, macOnly: Bool = false) -> PhoneCard {
        var approval = Approval(id: id, question: "Run?", detail: "", choices: choices, source: .code, taskID: task)
        if question { approval.askKind = "question" }
        return PhoneCard(approval: approval, macOnly: macOnly, faceID: faceID)
    }

    func testTheDrawerGroupsTodayYesterdayEarlierWithWhatNeedsYouFirst() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 16, hour: 15))!
        func at(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
        let home = PhoneHome(sessions: [
            PhoneSummary(id: 1, title: "Fix share-sheet crash", project: "askeden", status: .working, updatedAt: at(0.1)),
            PhoneSummary(id: 2, title: "Chat list redesign", project: "messenger", status: .done, updatedAt: at(1)),
            PhoneSummary(id: 3, title: "Passkey sign-in", project: "askeden", status: .working, updatedAt: at(2)),  // a card waits
            PhoneSummary(id: 4, title: "No-zoom lock", project: "askeden", status: .done, updatedAt: at(20)),     // yesterday 19:00
            PhoneSummary(id: 5, title: "README refresh", project: "model router", status: .done, updatedAt: at(80)),
            PhoneSummary(id: 6, title: "Old but running", project: "model router", status: .working, updatedAt: at(100)),
            PhoneSummary(id: 7, title: "No time", project: "model router", status: .done),
        ], attention: [card("c", task: 3)])
        let groups = home.drawerGroups(now: now, calendar: calendar)
        XCTAssertEqual(groups.map(\.title), ["Today", "Yesterday", "Earlier"])
        XCTAssertEqual(groups[0].sessions.map(\.id), [3, 1, 2, 6])  // needs you first, the rest newest first
        XCTAssertEqual(groups[1].sessions.map(\.id), [4])
        XCTAssertEqual(groups[2].sessions.map(\.id), [5, 7])
        // The search matches the title or the project; empty groups go.
        XCTAssertEqual(home.drawerGroups(query: "  MODEL ROUTER ", now: now, calendar: calendar).map(\.title), ["Today", "Earlier"])
        XCTAssertEqual(home.drawerGroups(query: "share", now: now, calendar: calendar).flatMap(\.sessions).map(\.id), [1])
        XCTAssertTrue(home.drawerGroups(query: "nothing like it", now: now, calendar: calendar).isEmpty)
        XCTAssertTrue(PhoneHome().drawerGroups().isEmpty)
    }

    func testTheAppOpensOnWhatNeedsYouElseTheNewestSession() {
        let old = Date(timeIntervalSince1970: 1_000), new = Date(timeIntervalSince1970: 2_000)
        var home = PhoneHome(sessions: [
            PhoneSummary(id: 1, title: "a", project: "p", status: .done, updatedAt: old),
            PhoneSummary(id: 2, title: "b", project: "p", status: .done, updatedAt: new),
        ])
        XCTAssertEqual(home.landingID, 2)
        home.sessions.append(PhoneSummary(id: 3, title: "c", project: "p", status: .needsYou, updatedAt: old))
        XCTAssertEqual(home.landingID, 3)
        home.sessions[2].status = .working
        home.attention = [card("x", task: 1)]
        XCTAssertEqual(home.landingID, 1)  // its card waits
        XCTAssertEqual(PhoneHome(sessions: [PhoneSummary(id: 9, title: "x", project: "p", status: .done),
                                            PhoneSummary(id: 8, title: "y", project: "p", status: .done)]).landingID, 9)  // the Mac's order
        XCTAssertNil(PhoneHome().landingID)
    }

    func testTheRunningStepShowsOnlyInTheStatusLine() {
        let rows = SessionModel.rows([
            PhoneEntry(i: 1, role: .user, text: "go"),
            PhoneEntry(i: 2, role: .tool, text: "Fixed it in 2 files"),
            PhoneEntry(i: 3, role: .tool, text: "Running tests · 3 of 41…"),
        ])
        let working = SessionModel.visibleRows(rows, working: true)
        XCTAssertEqual(working.map(\.id), ["u1", "s2"])
        if case .steps(let steps) = working[1] { XCTAssertEqual(steps.map(\.i), [2]) } else { XCTFail("steps") }
        XCTAssertEqual(SessionModel.visibleRows(rows, working: false), rows)
        let alone = SessionModel.rows([PhoneEntry(i: 1, role: .user, text: "go"), PhoneEntry(i: 2, role: .tool, text: "Reading…")])
        XCTAssertEqual(SessionModel.visibleRows(alone, working: true).map(\.id), ["u1"])
    }

    func testOneWordForWhereASessionIs() {
        XCTAssertEqual(GStatus.word(.working), "Working")
        XCTAssertEqual(GStatus.word(.needsYou), "Needs your OK")
        XCTAssertEqual(GStatus.word(.done), "Done")
        XCTAssertEqual(GStatus.drawerWord(.working), "Working…")
        XCTAssertEqual(GStatus.drawerWord(.done), "Done · ready to review")
        XCTAssertEqual(GStatus.drawerWord(.needsYou), "Needs your OK")
    }

    func testTheAskCardsWords() {
        XCTAssertEqual(AskCard.noLabel(card("a", task: 1)), "Not now")
        XCTAssertEqual(AskCard.noLabel(card("b", task: 1, choices: [ApprovalChoice(id: "allow", label: "Allow"), ApprovalChoice(id: "deny", label: "Deny")])), "Not now")
        XCTAssertEqual(AskCard.noLabel(card("c", task: 1, question: true, choices: [ApprovalChoice(id: "opt0", label: "A"), ApprovalChoice(id: "deny", label: "Skip")])), "Skip")
        XCTAssertTrue(AskCard.why(card("d", task: 1, faceID: true)).contains("Face ID"))
        XCTAssertTrue(AskCard.why(card("e", task: 1, macOnly: true)).contains("Touch ID on your Mac"))
    }

    /// The iPad's split: it opens on what needs the owner (else the newest), never over a
    /// session the owner opened; links and cards open their session.
    @MainActor
    func testNavigationWithoutTabs() {
        let store = EdenCodeStore()
        store.landsOnSession = true
        store.split = true
        store.home = PhoneHome(sessions: [PhoneSummary(id: 4, title: "a", project: "p", status: .done),
                                          PhoneSummary(id: 6, title: "b", project: "p", status: .needsYou)])
        store.land()
        XCTAssertEqual(store.openSession, 6)  // what needs you
        store.open(session: 4)
        store.land()
        XCTAssertEqual(store.openSession, 4)  // never over the owner's choice

        store.openChanges(5)
        XCTAssertEqual(store.openSession, 5)
        XCTAssertEqual(store.pane, .changes)

        store.startNew()
        XCTAssertNil(store.openSession)
        XCTAssertTrue(store.path.isEmpty)

        store.open(url: URL(string: "edencode://inbox")!)
        XCTAssertEqual(store.panel, .inbox)
        store.open(url: URL(string: "edencode://queue")!)
        XCTAssertEqual(store.panel, .queue)
        store.open(url: URL(string: "edencode://settings")!)
        XCTAssertEqual(store.panel, .settings)
        store.open(url: URL(string: "edencode://session/7")!)
        XCTAssertEqual(store.openSession, 7)
        XCTAssertNil(store.panel)
        store.open(url: URL(string: "edencode://new")!)
        XCTAssertNil(store.openSession)

        // A card opens inside its session; one without a session shows on its own.
        store.panel = .inbox
        store.show(card: card("c1", task: 6))
        XCTAssertEqual(store.openSession, 6)
        XCTAssertNil(store.panel)
        XCTAssertNil(store.sheetCard)
        store.show(card: card("c2", task: nil))
        XCTAssertEqual(store.sheetCard?.id, "c2")
    }

    /// The iPhone (the redesign's 1 A, 2026-11-11): it opens on its list of sessions, never on
    /// a session by itself; a session is pushed over the list and a pop closes it; its changes
    /// go over the session; ✎ goes back to the list and asks the new-session bar for the
    /// keyboard; links and cards push their session; anything else is the list.
    @MainActor
    func testTheIPhoneOpensOnItsListAndPushesASession() {
        let store = EdenCodeStore()
        store.landsOnSession = false
        store.home = PhoneHome(sessions: [PhoneSummary(id: 4, title: "a", project: "p", status: .done),
                                          PhoneSummary(id: 6, title: "b", project: "p", status: .needsYou)])
        store.land()
        XCTAssertNil(store.openSession, "the iPhone opened on a session")
        XCTAssertEqual(store.path, [])

        store.open(session: 6)
        XCTAssertEqual(store.path, [.session(6)])
        XCTAssertEqual(store.openSession, 6)
        store.showChanges(6)
        XCTAssertEqual(store.path, [.session(6), .changes(6)])
        store.path.removeLast()  // ‹ from the changes
        XCTAssertEqual(store.openSession, 6)
        store.path.removeLast()  // the edge swipe back to the list
        XCTAssertNil(store.openSession)

        store.openChanges(5)
        XCTAssertEqual(store.path, [.session(5), .changes(5)])
        XCTAssertEqual(store.openSession, 5)
        let asked = store.newTaskFocus
        store.startNew()
        XCTAssertEqual(store.path, [])
        XCTAssertNil(store.openSession)
        XCTAssertEqual(store.newTaskFocus, asked + 1, "the bar wasn't asked for the keyboard")

        store.open(url: URL(string: "edencode://session/7")!)
        XCTAssertEqual(store.path, [.session(7)])
        store.open(url: URL(string: "edencode://changes/8")!)
        XCTAssertEqual(store.path, [.session(8), .changes(8)])
        store.open(url: URL(string: "edencode://sessions")!)
        XCTAssertEqual(store.path, [])
        store.show(card: card("c1", task: 6))
        XCTAssertEqual(store.path, [.session(6)])
        store.goHome()
        XCTAssertNil(store.openSession)

        // The search covers the list; a result opened closes it.
        store.openSearch()
        XCTAssertTrue(store.searching)
        XCTAssertFalse(store.searchListens)
        store.open(session: 4)
        XCTAssertFalse(store.searching)
        store.openSearch(listening: true)
        XCTAssertTrue(store.searchListens)

        // An iPad narrowed into the iPhone's layout keeps the session it had open, pushed.
        let pad = EdenCodeStore()
        pad.split = true
        pad.open(session: 9)
        XCTAssertEqual(pad.path, [])
        pad.split = false
        pad.showingCompact()
        XCTAssertEqual(pad.path, [.session(9)])
        XCTAssertEqual(pad.openSession, 9)
    }

    /// The iPad's split: "See the changes" opens the pane beside the session, never a pushed
    /// page; a pane button opens its pane and shuts it when pressed again.
    @MainActor func testIPadPanesInsteadOfPushedChanges() {
        let store = EdenCodeStore()
        store.split = true
        store.openChanges(4)
        XCTAssertEqual(store.openSession, 4)
        XCTAssertEqual(store.pane, .changes)
        XCTAssertEqual(store.path, [])
        store.showChanges(4)
        XCTAssertEqual(store.path, [])
        store.toggle(.files)
        XCTAssertEqual(store.pane, .files)
        store.toggle(.files)
        XCTAssertNil(store.pane)
        // On the iPhone, the same calls push the Changes page.
        store.split = false
        store.showChanges(4)
        XCTAssertEqual(store.path, [.changes(4)])
    }

    /// The terminal's text: colour codes and titles gone, a carriage return starts the line
    /// over (a progress bar), a backspace takes a character back.
    func testTerminalTextIsTheShellsTextWithoutItsCodes() {
        var t = TerminalText()
        t.add("\u{1B}]0;title\u{7}\u{1B}[1;32mok\u{1B}[0m\r\n")
        XCTAssertEqual(t.text, "ok\n")
        t.add("10%\r50%\r100%\r\n")
        XCTAssertEqual(t.text, "ok\n100%\n")
        t.add("lx\u{8}s")
        XCTAssertEqual(t.text, "ok\n100%\nls")
        var capped = TerminalText(limit: 10)
        capped.add(String(repeating: "a", count: 25))
        XCTAssertEqual(capped.text.count, 10)
    }

    /// Plan and Bypass are in a session's mode menu (Bypass behind Face ID), once each.
    func testSessionModesAddPlanAndBypass() {
        let ids = CodeModes.forSession(CodeModes.phone).map(\.id)
        XCTAssertEqual(ids, ["ask", "edits", "plan", "auto"])
        XCTAssertEqual(CodeModes.forSession(CodeModes.phone + [PhoneOptions.Mode(id: "plan", name: "Plan")]).map(\.id).filter { $0 == "plan" }.count, 1)
    }

    /// An artifact entry decodes to a card; one without an id falls back to a note.
    func testArtifactEntriesDecode() throws {
        let json = #"[{"i":4,"role":"artifact","text":"Artifact: Mock (version 2)","aid":"ab12","version":2,"title":"Mock","kind":"html"},{"i":5,"role":"artifact","text":"x"}]"#
        let entries = try JSONDecoder().decode([PhoneEntry].self, from: Data(json.utf8))
        XCTAssertEqual(entries[0].artifact, PhoneEntry.Artifact(aid: "ab12", version: 2, title: "Mock", kind: "html"))
        XCTAssertEqual(entries[1].role, .note)
        XCTAssertEqual(SessionModel.rows(entries).first?.id, "a4")
    }

    /// The panes' actions reach the Mac as the window's own (companion_code.ACTIONS).
    func testPaneActionsGoToTheMacWindowsActions() async throws {
        let demo = DemoBackend.shared
        let files = try await demo.action("files", session: 2)
        XCTAssertTrue((files["project_files"]?["files"]?.arrayValue ?? []).count > 3)
        let git = try await demo.action("git", session: 2)
        XCTAssertEqual(git["code_git"]?["branch"]?.stringValue, "fix/cart-renewal")
        let recorder = Recorder()
        _ = try await recorder.action("effort", session: 9, ["effort": "high"])
        let calls = await recorder.calls
        XCTAssertEqual(calls, ["action effort 9"])
    }
}

/// A backend that only records what's asked.
actor Recorder: CodeBackend {
    var calls: [String] = []

    func action(_ name: String, session: Int?, fields: [String: JSONValue], timeout: TimeInterval) async throws -> CodeActionResult {
        calls.append("action \(name) \(session.map(String.init) ?? "-")")
        return CodeActionResult(["ok": true])
    }
    func termOpen(id: Int) async throws -> PhoneTermOpened {
        calls.append("term open \(id)")
        termOpens += 1
        if let error = fails["open"] { throw error }
        try? await Task.sleep(for: .milliseconds(20))  // (on the way, as a Mac's answer is)
        return PhoneTermOpened(term: "t\(termOpens)", next: 0)
    }
    func termRead(term: String, after: Int, wait: Int) async throws -> PhoneTermChunk {
        if let error = fails["read"] { throw error }
        if !termScript.isEmpty {
            var chunk = termScript.removeFirst()
            chunk.next = after + 1
            return chunk
        }
        // (Nothing new: a Mac holds the read; this one only a moment.)
        try await Task.sleep(for: .milliseconds(30))
        return PhoneTermChunk(data: "", next: after, dropped: false, exited: false)
    }
    func termWrite(term: String, data: String) async throws {
        if let error = fails["write"] { throw error }
        if let delay = writeDelays[data] { try? await Task.sleep(for: delay) }
        calls.append("term write \(data)")
    }
    func termResize(term: String, cols: Int, rows: Int) async throws {
        if let error = fails["resize"] { throw error }
        resizes.append("\(cols)x\(rows)")
    }
    func termClose(term: String) async throws { calls.append("term close \(term)") }

    /// The terminal: shells opened, what the next reads answer (in turn), the sizes taken, and
    /// writes that take a while (by their data).
    var termOpens = 0
    var termScript: [PhoneTermChunk] = []
    var resizes: [String] = []
    var writeDelays: [String: Duration] = [:]
    func scriptTerm(_ chunks: [PhoneTermChunk]) { termScript = chunks }
    func slowWrite(_ data: String, _ delay: Duration) { writeDelays[data] = delay }

    func home() async throws -> PhoneHome {
        if let error = fails["home"] { throw error }
        let now = homeNow
        // (Held, once: an answer still on its way while something else happens.)
        if let gate = homeGate {
            homeGate = nil
            await gate()
        }
        return now
    }
    /// What the next home call waits for before it answers (with the home it had when asked).
    var homeGate: (@Sendable () async -> Void)?
    func holdNextHome(_ gate: @escaping @Sendable () async -> Void) { homeGate = gate }
    func options() async throws -> PhoneOptions { PhoneOptions() }

    /// What a call throws while it's set ("home", "session", "usage", "new"): a Mac that can't
    /// be reached, a relay that's down, a 401, an answer that can't be read.
    var fails: [String: Error] = [:]
    func fail(_ call: String, with error: Error?) { fails[call] = error }
    /// The long poll's waits on the Mac, and the ones let go of before the Mac answered.
    var waits = 0
    var waitsLetGo = 0

    /// A session's entries, answered as a Mac does: 200 at a time from after; with tail (unless
    /// it plays an older Mac), the newest first and older pages before an entry.
    var transcript: [PhoneEntry] = []
    var knowsTail = true
    /// The long poll's requests: "after 0", "tail 100", "older 351".
    var asked: [String] = []

    func setTranscript(_ entries: [PhoneEntry], knowsTail: Bool) {
        transcript = entries
        self.knowsTail = knowsTail
    }

    func session(id: Int, after: Int, seen: Int, v: String, wait: Int) async throws -> PhoneView {
        if let error = fails["session"] { throw error }
        if wait > 0 && transcript.allSatisfy({ $0.i <= after }) {
            waits += 1
            do { try await Task.sleep(for: .seconds(wait)) } catch { waitsLetGo += 1; throw error }
        }
        asked.append("after \(after)")
        var view = PhoneView(id: id)
        let found = transcript.filter { $0.i > after }
        view.entries = Array(found.prefix(200))
        view.more = found.count > 200
        view.next = view.entries.last?.i ?? after
        view.v = "v"
        return view
    }

    func session(id: Int, after: Int, seen: Int, v: String, wait: Int, tail: Int, before: Int) async throws -> PhoneView {
        if let error = fails["session"] { throw error }
        guard knowsTail, tail > 0, before > 0 || after == 0 else {
            return try await session(id: id, after: after, seen: seen, v: v, wait: wait)
        }
        if before == 0 && wait > 0 && transcript.isEmpty { try await Task.sleep(for: .seconds(wait)) }
        asked.append(before > 0 ? "older \(before)" : "tail \(tail)")
        let found = before > 0 ? transcript.filter { $0.i < before } : transcript
        var view = PhoneView(id: id)
        view.entries = Array(found.suffix(tail))
        view.before = found.count > tail ? view.entries.first?.i ?? 0 : 0
        view.next = transcript.last?.i ?? 0
        view.v = "v"
        return view
    }

    func send(id: Int, text: String) async throws -> PhoneOK {
        if let error = fails["send"] { throw error }
        try? await Task.sleep(for: .milliseconds(20))
        calls.append("send \(id) \(text)")
        return PhoneOK(ok: true)
    }
    func send(id: Int, text: String, pictures: [CodeAttachment]) async throws -> PhoneOK {
        if let error = fails["pictures"] { throw error }
        calls.append("pictures \(id) \(pictures.count)")
        return PhoneOK(ok: true)
    }
    func steer(id: Int, text: String) async throws -> PhoneOK { calls.append("steer \(id) \(text)"); return PhoneOK(ok: true, steered: true) }
    func stop(id: Int) async throws -> PhoneOK { calls.append("stop \(id)"); return PhoneOK(ok: true) }
    func answer(card: String, choice: String, feedback: String?) async throws -> PhoneOK {
        calls.append("answer \(card) \(choice)")
        if let answerFails { throw answerFails }
        return PhoneOK(ok: true)
    }
    /// What answer throws when set: a Mac that won't take it from the phone, or hasn't it up.
    var answerFails: JarvisError?
    func failAnswers(_ error: JarvisError?) { answerFails = error }
    func setMode(id: Int, mode: String) async throws -> PhoneOK { calls.append("mode \(mode)"); return PhoneOK(ok: true) }
    func setModel(id: Int, ref: String) async throws -> PhoneOK { calls.append("model \(ref)"); return PhoneOK(ok: true) }
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?) async throws -> PhoneOK {
        if let error = fails["new"] { throw error }
        return PhoneOK(ok: true, id: 1)
    }
    /// What the archive answers (a Mac that didn't take it says no).
    var archives = true
    var homeNow = PhoneHome()
    func setArchives(_ yes: Bool, home: PhoneHome) {
        archives = yes
        homeNow = home
    }
    func archive(id: Int, archived: Bool) async throws -> PhoneOK { calls.append("archive \(id) \(archived)"); return PhoneOK(ok: archives) }
    func land(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
    func discard(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
    func unpin() async throws -> PhoneOK { PhoneOK(ok: true) }
    func changes(id: Int, view: String) async throws -> PhoneChanges { PhoneChanges(id: id, files: []) }
    func hunk(id: Int, hunks: [String], action: String, view: String) async throws -> PhoneHunkResult {
        try LiveBackend.decode(PhoneHunkResult.self, Data(#"{"ok": true}"#.utf8))
    }
    func comment(id: Int, comments: [PhoneComment]) async throws -> PhoneOK { PhoneOK(ok: true) }
    func receipts(id: Int) async throws -> PhoneReceipts {
        receiptsAsked += 1
        if let error = fails["receipts"] { throw error }
        return PhoneReceipts(receipts: [])
    }
    var receiptsAsked = 0
    func todos() async throws -> PhoneTodos { PhoneTodos(cards: []) }
    func startTodo(card: String) async throws -> PhoneOK { PhoneOK(ok: true) }
    func usage() async throws -> PhoneUsage {
        if let error = fails["usage"] { throw error }
        return PhoneUsage()
    }
    func openPullRequest(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }

    // MARK: Videos and documents (POST /api/code/upload, code/send's and code/new's files)

    /// The upload's pieces as they came: "name offset bytes upload" ("-" for none).
    var pieces: [String] = []
    /// What the next pieces answer, in turn; once it's used up, the Mac's own rules (below).
    var uploadScript: [Result<UploadReply, JarvisError>] = []
    /// The Mac's uploads still arriving: id -> bytes it has.
    var uploads: [String: Int] = [:]
    var uploadsStarted = 0
    func script(_ replies: [Result<UploadReply, JarvisError>]) { uploadScript = replies }

    func upload(name: String, size: Int, offset: Int, piece: Data, upload: String?) async throws -> UploadReply {
        pieces.append("\(name) \(offset) \(piece.count) \(upload ?? "-")")
        if !uploadScript.isEmpty {
            switch uploadScript.removeFirst() {
            case .success(let reply): return reply
            case .failure(let error): throw error
            }
        }
        // As companion_api.code_upload: an unknown id is 404, a piece elsewhere 409 {have}.
        let key: String
        if let upload {
            guard uploads[upload] != nil else { throw JarvisError.gone("no such upload: start again") }
            key = upload
        } else {
            uploadsStarted += 1
            key = "u\(uploadsStarted)"
            uploads[key] = 0
        }
        let have = uploads[key] ?? 0
        guard offset == have else { return .offset(upload: key, have: have) }
        let now = have + piece.count
        guard now < size else {
            uploads[key] = nil
            return .done(path: "/Users/me/Documents/Eden Code/From iPhone/\(name)", name: name)
        }
        uploads[key] = now
        return .took(upload: key, have: now)
    }

    func send(id: Int, text: String, pictures: [CodeAttachment], files: [String]) async throws -> PhoneOK {
        guard !files.isEmpty else { return try await send(id: id, text: text, pictures: pictures) }
        calls.append("files \(id) \(text) \(files.joined(separator: ","))")
        return PhoneOK(ok: true)
    }

    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?, files: [String]) async throws -> PhoneOK {
        guard !files.isEmpty else {
            return try await newSession(directory: directory, prompt: prompt, mode: mode, model: model, isolated: isolated)
        }
        if let error = fails["new"] { throw error }
        calls.append("new \(directory) \(prompt) \(files.joined(separator: ","))")
        return PhoneOK(ok: true, id: 1)
    }
}

/// What keeps a long session quick on the iPhone (2026-11-06, "insanely laggy"): it opens on
/// its newest entries and reads back a page at a time; an answer with nothing new (or only
/// streamed words) leaves the transcript alone; the store keeps the last few sessions; the
/// replies' Markdown and the terminal's blocks draw exactly as before.
@MainActor
final class SessionSpeedTests: XCTestCase {
    private func entries(_ range: ClosedRange<Int>) -> [PhoneEntry] {
        range.map { PhoneEntry(i: $0, role: $0 % 3 == 0 ? .tool : $0 % 3 == 1 ? .user : .assistant, text: "entry \($0)") }
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<300 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done())
    }

    func testASessionOpensOnItsNewestAndReadsBackAPageAtATime() async throws {
        let mac = Recorder()
        await mac.setTranscript(entries(1...450), knowsTail: true)
        let model = SessionModel(id: 5, backend: mac)
        model.start()
        try await until { model.loaded }
        XCTAssertEqual(model.entries.map(\.i), Array(351...450))
        XCTAssertEqual(model.olderBefore, 351)
        XCTAssertEqual(model.cursor.next, 450)  // the long poll carries on from the newest
        while model.olderBefore > 0 { await model.loadOlder() }
        XCTAssertEqual(model.entries.map(\.i), Array(1...450))
        XCTAssertEqual(model.rows, SessionModel.rows(model.entries))
        model.stopWatching()
        let asked = await mac.asked
        XCTAssertEqual(Array(asked.prefix(5)), ["tail 100", "older 351", "older 251", "older 151", "older 51"])
    }

    func testAnOlderMacStillGetsItFromTheFirstEntry() async throws {
        let mac = Recorder()
        await mac.setTranscript(entries(1...450), knowsTail: false)
        let model = SessionModel(id: 5, backend: mac)
        model.start()
        try await until { model.entries.count == 450 }
        XCTAssertEqual(model.olderBefore, 0)  // nothing to read back to
        model.stopWatching()
        let asked = await mac.asked
        XCTAssertEqual(Array(asked.prefix(3)), ["after 0", "after 200", "after 400"])
    }

    func testAnAnswerWithNothingNewLeavesTheTranscriptAlone() {
        final class Flag: @unchecked Sendable { var moved = false }
        let model = SessionModel(id: 5, backend: Recorder())
        var first = PhoneView(id: 5)
        first.status = .working
        first.entries = entries(1...3)
        first.next = 3
        first.v = "a"
        model.apply(first)
        let flag = Flag()
        func watch() {
            flag.moved = false
            withObservationTracking { _ = model.entries; _ = model.shownRows; _ = model.view } onChange: { flag.moved = true }
        }
        // A wait that timed out: nothing new.
        watch()
        var same = first
        same.entries = []
        model.apply(same)
        XCTAssertFalse(flag.moved)
        // Streamed words: only the live bubble's.
        watch()
        var streaming = same
        streaming.live = "Hel"
        streaming.v = "b"
        model.apply(streaming)
        XCTAssertFalse(flag.moved)
        XCTAssertEqual(model.live, "Hel")
        XCTAssertEqual(model.cursor.v, "b")
        // A new entry does move it.
        watch()
        var more = streaming
        more.entries = entries(4...4)
        model.apply(more)
        XCTAssertTrue(flag.moved)
        XCTAssertEqual(model.entries.map(\.i), [1, 2, 3, 4])
    }

    func testTheStoreKeepsTheLastSessionsAndForgetsThemWithTheMac() {
        let store = EdenCodeStore()
        store.startDemo()
        let five = store.sessionModel(5)
        XCTAssertNotNil(five)
        XCTAssertTrue(store.sessionModel(5) === five)  // opened again: the same, where it was
        for id in 100..<(100 + EdenCodeStore.sessionsKept) { _ = store.sessionModel(id) }
        XCTAssertFalse(store.sessionModel(5) === five)  // the oldest went
        let six = store.sessionModel(6)
        six?.start()
        store.startDemo()
        XCTAssertFalse(store.sessionModel(6) === six)  // a new backend: none kept
        XCTAssertEqual(six?.watching, false)  // and the old one's long poll stopped
    }

    /// The store's model is shared: SwiftUI shows a session's new screen (a new text size, the
    /// iPad's layout changing) before the old one goes, and the old one going mustn't stop the
    /// long poll the new one is showing.
    func testAScreenGoingLeavesTheLongPollToTheOneThatCameInItsPlace() {
        let model = SessionModel(id: 5, backend: Recorder())
        model.start()  // the screen
        model.start()  // its new self, on screen before the old one goes
        model.stopWatching()  // the old one goes
        XCTAssertTrue(model.watching)
        model.stopWatching()  // the new one goes too
        XCTAssertFalse(model.watching)
        model.start()
        model.start()
        model.forget()  // the store lets it go (another Mac): stopped, whoever watched
        XCTAssertFalse(model.watching)
        model.start()
        model.stopWatching()  // counted from nothing again
        XCTAssertFalse(model.watching)
    }

    /// Leaving a session: the long poll waiting on the Mac is let go of at once, and nothing
    /// more is asked for a screen that's gone.
    func testLeavingASessionLetsGoOfItsLongPoll() async throws {
        let mac = Recorder()
        await mac.setTranscript(entries(1...3), knowsTail: true)
        let model = SessionModel(id: 5, backend: mac)
        model.start()
        try await until { model.loaded }
        func eventually(_ check: () async -> Bool) async throws {
            for _ in 0..<300 {
                if await check() { return }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        try await eventually { await mac.waits > 0 }
        let waiting = await mac.waits
        XCTAssertEqual(waiting, 1, "the long poll isn't waiting on the Mac")
        model.stopWatching()  // the screen went
        try await eventually { await mac.waitsLetGo > 0 }
        let letGo = await mac.waitsLetGo
        XCTAssertEqual(letGo, 1, "the request on its way wasn't let go of")
        try await Task.sleep(for: .milliseconds(300))
        let waits = await mac.waits
        XCTAssertEqual(waits, 1, "it asked the Mac again after the screen went")
        XCTAssertFalse(model.watching)
    }

    /// The session's screen gone from the window (the back button, the edge swipe, another
    /// session on the iPad): its long poll stops with it.
    func testTheSessionScreenGoingStopsItsLongPoll() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.open(session: 5)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: SessionScreen(id: 5).environment(store))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .milliseconds(800))
        let model = try XCTUnwrap(store.sessionModel(5))
        XCTAssertTrue(model.watching, "the screen didn't start its long poll")
        window.rootViewController = nil
        window.isHidden = true
        try await until { !model.watching }
        XCTAssertFalse(model.watching, "the long poll ran on for a screen that's gone")
    }

    /// The replies' Markdown, read once (ReplyMarkdown), draws pixel for pixel as
    /// Text(LocalizedStringKey) drew it.
    func testRepliesDrawTheirMarkdownAsBefore() {
        let texts = [
            "Plain words.",
            "Some **bold**, *italic*, `code`, ~~struck~~ and [a link](https://example.com).",
            "Two lines\nand  two  spaces,\n\nthen a gap.",
            "100% sure, 50 % maybe, %@ and %d left as typed.",
            "- a list\n- of two\n# not a heading",
            "Back\\slash, under_score_s and a_b_c.",
        ]
        func picture(_ text: Text) -> Data? {
            let renderer = ImageRenderer(content: text.font(.eden(size: 16)).lineSpacing(5).foregroundStyle(EdenTheme.ink).frame(width: 320, alignment: .leading))
            renderer.scale = 3
            return renderer.uiImage?.pngData()
        }
        for text in texts {
            let before = picture(Text(LocalizedStringKey(text)))
            XCTAssertNotNil(before)
            XCTAssertEqual(before, picture(Text(ReplyMarkdown.text(text))), text)
        }
    }

    func testTerminalBlocksKeepTheirNumbersAsOutputComes() {
        var t = TerminalText(limit: 100_000)
        t.add((1...200).map { "line \($0)" }.joined(separator: "\n") + "\n$ ")
        XCTAssertEqual(t.blocks.map(\.id), [0, 1, 2, 3])  // 64, 64, 64 and 8 lines
        XCTAssertEqual(t.blocks.map(\.text).joined(separator: "\n"), t.earlier)
        let before = t.blocks
        t.add("ls")
        XCTAssertEqual(t.blocks, before)  // typing at the prompt changes no block
        t.add("\nmore\n$ ")
        XCTAssertEqual(Array(t.blocks.dropLast()), Array(before.dropLast()))  // only the last one moved
        var blank = TerminalText()
        blank.add("a\n\nb\n$ ")
        XCTAssertEqual(blank.blocks.map(\.text), ["a\n \nb"])
        var capped = TerminalText(limit: 300)
        let all = (1...100).map { "l\($0)" }.joined(separator: "\n") + "\n"
        capped.add(all)
        XCTAssertEqual(capped.text.count, 300)
        // (Exactly the newlines that went off the front, counted from the input itself.)
        let dropped = all.prefix(all.count - 300).filter { $0 == "\n" }.count
        XCTAssertEqual(capped.droppedLines, dropped)
        XCTAssertEqual(capped.blocks.first?.id, dropped / TerminalText.blockLines)
        XCTAssertEqual(capped.blocks.map(\.text).joined(separator: "\n"), capped.earlier)
    }

    /// The iPhone's shell fills its screen: about 50 columns across a portrait iPhone at the
    /// phone's size, more in landscape, never under the Mac's minimum of 20 × 5.
    func testThePhonesTerminalIsSizedToItsScreen() {
        let portrait = Term.grid(CGSize(width: 393 - 24, height: 600), size: Term.phoneSize)
        XCTAssertTrue((45...56).contains(portrait.cols), "\(portrait.cols) columns")
        XCTAssertTrue((30...45).contains(portrait.rows), "\(portrait.rows) rows")
        let landscape = Term.grid(CGSize(width: 852 - 24, height: 300), size: Term.phoneSize)
        XCTAssertGreaterThan(landscape.cols, portrait.cols * 2 - 5)
        XCTAssertEqual(Term.grid(CGSize(width: 10, height: 10), size: Term.phoneSize).cols, 20)
        XCTAssertEqual(Term.grid(CGSize(width: 10, height: 10), size: Term.phoneSize).rows, 5)
        XCTAssertLessThan(Term.grid(CGSize(width: 369, height: 600), size: Term.size).cols, portrait.cols)
    }

    /// The blocks stacked are as tall as the one text was (blank lines included).
    func testTerminalBlocksStackToTheHeightOfOneText() {
        let lines = (1...150).map { $0 % 7 == 0 ? "" : "line \($0)" }
        var t = TerminalText()
        t.add(lines.joined(separator: "\n") + "\n$ ")
        let one = Text(lines.joined(separator: "\n")).font(Term.font).fixedSize(horizontal: true, vertical: false)
        let stacked = VStack(alignment: .leading, spacing: 0) {
            ForEach(t.blocks) { TerminalBlock(text: $0.text) }
        }
        let room = CGSize(width: 4000, height: 100_000)
        let a = UIHostingController(rootView: one).sizeThatFits(in: room)
        let b = UIHostingController(rootView: stacked).sizeThatFits(in: room)
        XCTAssertEqual(a.height, b.height, accuracy: 0.5)
    }
}
