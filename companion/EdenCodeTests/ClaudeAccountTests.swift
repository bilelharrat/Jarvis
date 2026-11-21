import XCTest
@testable import EdenCode

/// A session's Claude account from the phone (owner, 2026-11-20: "Make it so I can switch
/// accounts when in the Eden code app"): the Mac's view carries the messages that wait, why
/// they wait and every account's week (features/code_phone.py, code_claude_plan.session_accounts);
/// POST /account picks the account. The words the phone shows for them, held to the owner's day:
/// "Claude account 3" past the weekly stop, three messages from the iPhone waiting.
final class ClaudeAccountTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try LiveBackend.decode(T.self, Data(json.utf8))
    }

    /// A fixed calendar: US English, UTC; now is Friday 20 November 2026, 3 PM.
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15))! }
    private func at(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }
    /// Equal words, whichever space the date formatter puts before AM/PM (iOS uses a narrow
    /// no-break one, U+202F, so "6 PM" doesn't break across lines).
    private func assertWords(_ said: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let plain = said.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
        XCTAssertEqual(plain, expected, file: file, line: line)
    }

    /// The view as the Mac sends it for the owner's session (tests/test_code_phone_accounts.py).
    private var heldView: String {
        let resets = at(day: 20, hour: 18).timeIntervalSince1970
        let own = at(day: 24, hour: 9).timeIntervalSince1970
        return """
        {"id": 99, "title": "fix the login", "status": "waiting", "next": 1, "seen": 0, "v": "x", "entries": [],
         "queue": [{"id": 1, "text": "fix the login"}, {"id": 2, "text": "and the logout"}, {"id": 3, "text": "are you there?"}],
         "queued": 3,
         "hold": {"why": "Stopped: admin@example.com is at 100% of its week (the stop is 85%; it resets Fri 6 PM). Settings › Models changes the stop.",
                  "kind": "claude_account", "account": "6a9beaf2", "until": \(resets), "waiting": 3},
         "claude": {"pinned": null, "account": "6a9beaf2", "live": null, "spread": false, "week_stop": 0.85, "accounts": [
            {"id": "", "name": "rparker@live.com", "label": "", "default": true, "signed_in": true, "checked": true,
             "week_used": 0.44, "week_resets": \(own), "five_used": null, "five_resets": 0, "stopped": false, "held": false},
            {"id": "6a9beaf2", "name": "admin@example.com", "label": "Claude account 3", "default": false, "signed_in": true,
             "checked": true, "week_used": 1.0, "week_resets": \(resets), "five_used": 0.1, "five_resets": 0, "stopped": true, "held": false}]}}
        """
    }

    func testAHeldSessionsViewCarriesItsWaitingMessagesWhyAndItsAccounts() throws {
        let view = try decode(PhoneView.self, heldView)
        XCTAssertEqual(view.queue.map(\.text), ["fix the login", "and the logout", "are you there?"])
        XCTAssertEqual(view.queue.map(\.id), ["1", "2", "3"])
        XCTAssertEqual(view.queued, 3)
        let hold = try XCTUnwrap(view.hold)
        XCTAssertTrue(hold.onAccount)
        XCTAssertEqual(hold.account, "6a9beaf2")
        XCTAssertEqual(hold.until, at(day: 20, hour: 18))
        XCTAssertEqual(hold.waiting, 3)
        let claude = try XCTUnwrap(view.claude)
        XCTAssertNil(claude.pinned)
        XCTAssertTrue(claude.automatic)
        XCTAssertEqual(claude.account, "6a9beaf2")
        XCTAssertEqual(claude.weekStop, 0.85)
        let (own, three) = (claude.accounts[0], claude.accounts[1])
        XCTAssertEqual(own.id, "")
        XCTAssertTrue(own.isDefault)
        XCTAssertEqual(own.weekUsed, 0.44)
        XCTAssertNil(own.fiveUsed)
        XCTAssertNil(own.fiveResets)  // (0: not known)
        XCTAssertEqual(three.label, "Claude account 3")
        XCTAssertTrue(three.stopped)
        XCTAssertEqual(claude.current?.id, "6a9beaf2")
    }

    func testAnOlderMacsViewHasNoneOfThem() throws {
        let view = try decode(PhoneView.self, """
        {"id": 5, "status": "done", "next": 1, "entries": []}
        """)
        XCTAssertEqual(view.queue, [])
        XCTAssertEqual(view.queued, 0)
        XCTAssertNil(view.hold)
        XCTAssertNil(view.claude)
        let summary = try decode(PhoneSummary.self, #"{"id": 5, "title": "a", "status": "done"}"#)
        XCTAssertFalse(summary.held)
        let held = try decode(PhoneSummary.self, #"{"id": 5, "title": "a", "status": "waiting", "held": true}"#)
        XCTAssertTrue(held.held)
    }

    func testAPinnedAccountAndTheMacsAnswer() throws {
        let reply = try decode(PhoneAccountReply.self, """
        {"ok": true, "said": "This session now runs on rparker@live.com.", "hold": null,
         "claude": {"pinned": "", "account": "", "accounts": [{"id": "", "name": "rparker@live.com", "default": true}]}}
        """)
        XCTAssertTrue(reply.ok)
        XCTAssertEqual(reply.said, "This session now runs on rparker@live.com.")
        XCTAssertNil(reply.hold)
        XCTAssertEqual(reply.claude?.pinned, "")  // ("" is Claude Code's own account, not Automatic)
        XCTAssertFalse(reply.claude?.automatic ?? true)
        let refused = try decode(PhoneAccountReply.self, #"{"ok": false, "said": "admin@example.com isn't signed in."}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertNil(refused.claude)
        // Automatic goes to the Mac as null.
        let body = String(decoding: try JSONValue.object(["id": .int(9), "account": .null]).encoded(), as: UTF8.self)
        XCTAssertTrue(body.contains(#""account":null"#), body)
    }

    // MARK: - The words

    func testEachAccountsRowSaysItsWeekAndWhenItResets() throws {
        let claude = try XCTUnwrap(try decode(PhoneView.self, heldView).claude)
        let (own, three) = (claude.accounts[0], claude.accounts[1])
        assertWords(AccountText.note(own, stop: 0.85, now: now, calendar: calendar),
                       "Claude Code’s usual sign-in · Week 44% used · resets Tue 9 AM")
        assertWords(AccountText.note(three, stop: 0.85, now: now, calendar: calendar),
                       "Claude account 3 · Week 100% used · past your 85% stop · resets 6 PM")
        assertWords(AccountText.note(own, stop: 0.85, now: now, calendar: calendar, spoken: true),
                       "Claude Code’s usual sign-in · Week 44% used · resets Tuesday 9 AM")
        XCTAssertEqual(AccountText.short(three), "Claude account 3")
        XCTAssertEqual(AccountText.short(own), "rparker@live.com")
        var out = three
        out.signedIn = false
        XCTAssertEqual(AccountText.note(out, stop: 0.85), "Claude account 3 · Not signed in on your Mac")
        XCTAssertFalse(AccountText.pickable(out))
        out.checked = false
        XCTAssertEqual(AccountText.note(out, stop: 0.85), "Claude account 3 · Not checked yet")
        XCTAssertTrue(AccountText.pickable(out))  // (the Mac looks when it's picked)
        XCTAssertEqual(AccountText.automaticNote(claude), "The account your Mac’s Settings picks · now Claude account 3")
        XCTAssertEqual(AccountText.value(claude).words, "Automatic · Claude account 3")
        XCTAssertTrue(AccountText.value(claude).stopped)
        XCTAssertEqual(AccountText.value(claude, picking: .some("")).words, "rparker@live.com")
        XCTAssertFalse(AccountText.value(claude, picking: .some("")).stopped)
    }

    func testResetTimesAsTheMacsStopLineSaysThem() {
        assertWords(AccountText.when(at(day: 20, hour: 18), now: now, calendar: calendar), "6 PM")
        assertWords(AccountText.when(at(day: 20, hour: 18, minute: 30), now: now, calendar: calendar), "6:30 PM")
        assertWords(AccountText.when(at(day: 21, hour: 9), now: now, calendar: calendar), "tomorrow 9 AM")
        assertWords(AccountText.when(at(day: 24, hour: 9), now: now, calendar: calendar), "Tue 9 AM")
        assertWords(AccountText.when(at(day: 30, hour: 9), now: now, calendar: calendar), "Nov 30, 9 AM")
        assertWords(AccountText.at(at(day: 20, hour: 18), now: now, calendar: calendar), "at 6 PM")
        assertWords(AccountText.at(at(day: 24, hour: 9), now: now, calendar: calendar, spoken: true), "on Tuesday at 9 AM")
    }

    func testTheHeldBannerSaysWhyWhenAndHowManyWait() throws {
        let view = try decode(PhoneView.self, heldView)
        let hold = try XCTUnwrap(view.hold)
        let banner = AccountText.banner(hold, claude: view.claude, now: now, calendar: calendar)
        XCTAssertEqual(banner.title, "On hold: Claude account 3 is past your weekly stop")
        assertWords(banner.detail, "It frees up at 6 PM. 3 messages wait for it. Switch account to go on now.")
        XCTAssertTrue(banner.switchable)
        // Nothing waits yet: the next message would.
        var empty = hold
        empty.waiting = 0
        assertWords(AccountText.banner(empty, claude: view.claude, now: now, calendar: calendar).detail,
                       "It frees up at 6 PM. A message sent now waits for it. Switch account to go on now.")
        // Every other account past the stop too: no "go on now".
        var all = try XCTUnwrap(view.claude)
        all.accounts[0].stopped = true
        assertWords(AccountText.banner(hold, claude: all, now: now, calendar: calendar).detail,
                       "It frees up at 6 PM. 3 messages wait for it.")
        // Another hold (a spending cap): the Mac's words, no account to switch.
        let cap = PhoneHold(why: "On hold: this session has spent its $5 limit. Raise it in Usage to go on.", waiting: 1)
        let capped = AccountText.banner(cap, claude: view.claude, now: now, calendar: calendar)
        XCTAssertEqual(capped.title, "On hold")
        XCTAssertEqual(capped.detail, "On hold: this session has spent its $5 limit. Raise it in Usage to go on. 1 message waits.")
        XCTAssertFalse(capped.switchable)
        XCTAssertEqual(AccountText.waitingTag(held: true), "Waiting · on hold")
        XCTAssertEqual(AccountText.waitingTag(held: false), "Waiting")
    }

    // MARK: - Switching

    /// The demo's held session (DemoBackend, session 98): switching to Claude Code's own account
    /// frees it, the banner goes with the Mac's answer, and the three messages go in.
    @MainActor
    func testSwitchingAccountFreesTheHeldSession() async throws {
        let mac = DemoBackend()
        let model = SessionModel(id: DemoBackend.heldID, backend: mac)
        model.apply(mac.view(DemoBackend.heldID))
        XCTAssertNotNil(model.view.hold)
        XCTAssertEqual(model.view.queue.count, 3)
        let ok = await model.setAccount("")
        XCTAssertTrue(ok)
        XCTAssertNil(model.view.hold)
        XCTAssertEqual(model.view.claude?.pinned, "")
        XCTAssertEqual(model.said, "This session now runs on \(DemoBackend.accounts[0]).")
        XCTAssertTrue(model.pickingAccount == nil, "still picking")
        model.apply(mac.view(DemoBackend.heldID))
        XCTAssertEqual(model.view.queue, [])
        XCTAssertEqual(model.entries.filter { $0.role == .user }.suffix(3).map(\.text), DemoBackend.heldQueue)
        // Back on account 3, past the stop: held again; Automatic now stands for the own account.
        _ = await model.setAccount(DemoBackend.accountThree)
        XCTAssertNotNil(model.view.hold)
        _ = await model.setAccount(nil)
        XCTAssertNil(model.view.hold)
        XCTAssertNil(model.view.claude?.pinned)
    }

    /// A Mac from before /account: the owner reads why, nothing changes.
    @MainActor
    func testAnOlderMacSaysItCantYet() async {
        let model = SessionModel(id: 5, backend: Recorder())
        let ok = await model.setAccount("")
        XCTAssertFalse(ok)
        XCTAssertNotNil(model.problem)
    }
}
