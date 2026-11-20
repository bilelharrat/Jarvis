import ActivityKit
import CryptoKit
import UserNotifications
import XCTest
@testable import EdenCode

/// The Lock Screen (the iPhone redesign's 4 A and 7 B, 2026-11-11): a session's Live Activity
/// state as Eden Code's Mac pushes it (companion_live), the words it seals for this phone
/// (opened with the Mac's own test vector), what the card shows and when Allow may answer
/// there, the notification's Allow / Deny / Reply instead…, and the answers they send.
@MainActor
final class LockScreenTests: XCTestCase {
    typealias State = JarvisActivityAttributes.ContentState

    override func tearDown() {
        LockScreen.backendsForTests = nil
        LockScreen.ownerCheckForTests = nil
        LockScreen.inFrontForTests = nil
        DeviceLock.unlockedForTests = nil
        super.tearDown()
    }

    private final class Said: @unchecked Sendable {
        var reasons: [String] = []
    }

    private func bytes(_ key: SymmetricKey) -> Data { key.withUnsafeBytes { Data($0) } }

    private func state(_ json: String) throws -> State {
        try JSONDecoder().decode(State.self, from: Data(json.utf8))
    }

    // MARK: - What the Mac pushes

    func testTheMacsAskAndWorkingStatesAreRead() throws {
        let asking = try state("""
        {"title": "Eden Code · askeden", "status": "Needs you", "detail": "Waiting for you", "needsYou": true,
         "updatedAt": 1800000000, "startedAt": 1799999866, "model": "Opus 5.5", "cost": 1.42,
         "ask": {"id": "c0ffee000001", "line": "Can I run a command?", "deny": "deny", "allow": "allow", "faceID": true},
         "sealed": "AAAAAAAAAAAAAAAAgf+/SB+6vmt2Wv9OiNUhRhIB+aCqnZgFoKBOHJ8DzoxQrBff330Q"}
        """)
        XCTAssertTrue(asking.needsYou)
        XCTAssertEqual(asking.ask, .init(id: "c0ffee000001", line: "Can I run a command?", allow: "allow", deny: "deny", faceID: true))
        XCTAssertEqual(asking.startedAt, 1_799_999_866)
        XCTAssertEqual(asking.model, "Opus 5.5")
        XCTAssertEqual(asking.cost, 1.42)
        XCTAssertNotNil(asking.sealed)

        let working = try state("""
        {"title": "Eden Code · askeden", "status": "Working", "detail": "Running a command", "needsYou": false,
         "updatedAt": "1800000000", "progress": 0.756, "done": 31, "total": "41", "words": {"t": "Fix share-sheet crash", "s": "Running tests"}}
        """)
        XCTAssertEqual(working.done, 31)
        XCTAssertEqual(working.total, 41)
        XCTAssertEqual(working.words, .init(title: "Fix share-sheet crash", step: "Running tests"))
        XCTAssertNil(working.ask)

        // An older Mac's state still reads, and an odd field never fails the update.
        let old = try state(#"{"title": "Eden Code · alpha", "status": "Working", "detail": "", "needsYou": false, "updatedAt": 1, "ask": {"line": "no id"}}"#)
        XCTAssertNil(old.ask)
        XCTAssertNil(old.receipt)
        // What the app writes reads back the same.
        let again = try JSONDecoder().decode(State.self, from: JSONEncoder().encode(asking))
        XCTAssertEqual(again, asking)
    }

    func testTheReceiptIsSaidAsTheMacSaysIt() throws {
        let done = try state("""
        {"title": "Eden Code · eden messenger", "status": "Done", "detail": "", "needsYou": false, "updatedAt": 1,
         "receipt": {"outcome": "done", "files": 3, "seconds": 540, "cost": 0.38, "tests": "18 tests passed"},
         "words": {"t": "Chat list redesign"}}
        """)
        let card = LiveCard(done, session: 4, words: done.ownWords(keys: { [] }))
        XCTAssertEqual(card.phase, .done)
        XCTAssertEqual(card.doneTitle, "Chat list redesign is done")
        XCTAssertEqual(card.doneLines, ["18 tests passed · 3 files changed", "Took 9 min · $0.38"])
        // The same rules as companion_live.receipt_lines (its tests use these numbers).
        XCTAssertEqual(LiveCard.receiptLines(.init(files: 1, seconds: 40)), ["1 file changed", "Took 40 s"])
        XCTAssertEqual(LiveCard.receiptLines(.init(tests: "Tests failed", files: 0)), ["Tests failed", ""])
        XCTAssertEqual(LiveCard.receiptLines(.init(files: 0, seconds: 150, cost: 1.005))[1], "Took 3 min · $1.00")
        XCTAssertEqual(LiveCard.doneTitle("", outcome: "stopped"), "Eden Code stopped")
        XCTAssertEqual(LiveCard.doneTitle("Fix it", outcome: "failed"), "Fix it failed")
    }

    func testTheReceiptSaysWhenTheTurnEnded() throws {
        // The Mac's time (receipt.at) is what "25 min ago" counts from.
        let done = try state("""
        {"title": "Eden Code · eden messenger", "status": "Done", "detail": "", "needsYou": false, "updatedAt": 1800001500,
         "receipt": {"outcome": "done", "at": 1800000000, "files": 3}}
        """)
        XCTAssertEqual(done.receipt?.at, 1_800_000_000)
        XCTAssertEqual(LiveCard(done, session: 4, words: nil).finishedAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(try JSONDecoder().decode(State.self, from: JSONEncoder().encode(done)), done)
        // An older Mac's receipt has no time: the last update's.
        var older = done
        older.receipt?.at = nil
        XCTAssertEqual(LiveCard(older, session: 4, words: nil).finishedAt, Date(timeIntervalSince1970: 1_800_001_500))
        // Still working: no time.
        XCTAssertNil(LiveCard(State(title: "t", status: "Working", updatedAt: 1), session: 4, words: nil).finishedAt)
    }

    // MARK: - Sealed words

    func testSealedWordsOpenWithTheKeyFromThisPhonesToken() throws {
        // The Mac's own vector (tests/test_companion_lockscreen.py): its device-token hash "ab"×32.
        let key = Sealed.key(tokenHash: String(repeating: "ab", count: 32))
        let hex = key.withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hex, "14e1aa0a5ba71becc6e3723677f984b3d233b7cc2a48da9279eca54fe274d69c")
        let sealed = "AAAAAAAAAAAAAAAAgf+/SB+6vmt2Wv9OiNUhRhIB+aCqnZgFoKBOHJ8DzoxQrBff330Q"
        XCTAssertEqual(Sealed.open(sealed, keys: [key]), ["t": "Passkey sign-in"])
        // Another phone's key, or none: nothing opens.
        XCTAssertNil(Sealed.open(sealed, keys: [Sealed.key(token: "someone else")]))
        XCTAssertNil(Sealed.open(sealed, keys: []))
        XCTAssertNil(Sealed.open("not base64!", keys: [key]))
        // From the token itself: the hash the Mac keeps (SHA-256, hex), then the same key.
        let token = "the device token the phone keeps"
        let hash = SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(bytes(Sealed.key(token: token)), bytes(Sealed.key(tokenHash: hash)))
    }

    func testTheCardShowsTheOwnersWordsWhenItCanOpenThem() throws {
        let key = Sealed.key(tokenHash: String(repeating: "ab", count: 32))
        let full = "AAAAAAAAAAAAAAAAgf+/SB+6vmt2Wv9OiNUhRhIB+aCqncnrPHI7K+fSxUFd5ZcMTesmfOQTDkqCfiAaDBX/iyT+pCs5zcuzIZg3WUj/1vCv2Obl41ymceeF1wabiy4ol/ie0DSED9tMVeMhx882qxstEhmWbmcBalievjd/sgpH0guz5hway8Vygc2m4yWcAP8E5mXgnJKvjd0/"
        var asking = State(title: "Eden Code · askeden", status: "Needs you", detail: "Waiting for you", needsYou: true, updatedAt: 1,
                           ask: .init(id: "c1", line: "Can I run a command?", allow: "allow", deny: "deny", faceID: true), sealed: full)
        let words = asking.ownWords(keys: { [key] })
        XCTAssertEqual(words, .init(title: "Passkey sign-in", step: "Running swift test", question: "Run a database migration",
                                    command: "wrangler d1 migrations apply eden --remote"))
        var card = LiveCard(asking, session: 6, words: words)
        XCTAssertEqual(card.phase, .asking)
        XCTAssertEqual(card.title, "Passkey sign-in")
        XCTAssertEqual(card.question, "Run a database migration")
        XCTAssertEqual(card.command, "wrangler d1 migrations apply eden --remote")
        XCTAssertEqual(card.allow, "allow")
        XCTAssertEqual(card.deny, "deny")
        XCTAssertEqual(card.url, URL(string: "edencode://session/6"))

        // Without the words (no key here), the command can't show: Allow opens the app instead.
        card = LiveCard(asking, session: 6, words: asking.ownWords(keys: { [] }))
        XCTAssertEqual(card.title, "Eden Code · askeden")
        XCTAssertEqual(card.question, "Can I run a command?")
        XCTAssertEqual(card.command, "")
        XCTAssertNil(card.allow)
        XCTAssertEqual(card.deny, "deny")

        // Only the Mac may allow it: Deny here, the rest in the app.
        asking.ask?.macOnly = true
        asking.ask?.allow = nil
        XCTAssertNil(LiveCard(asking, session: 6, words: words).allow)
    }

    func testTheWorkingCardSaysTheStepItsCountAndWhatItCost() {
        let working = State(title: "Eden Code · askeden", status: "Working", detail: "Running a command", progress: 0.756, updatedAt: 1,
                            startedAt: 1_000, done: 31, total: 41, model: "Opus 5.5", cost: 1.42,
                            words: .init(title: "Fix share-sheet crash", step: "Running tests"))
        let card = LiveCard(working, session: 5, words: working.words)
        XCTAssertEqual(card.phase, .working)
        XCTAssertEqual(card.title, "Fix share-sheet crash")
        XCTAssertEqual(card.step, "Running tests · 31 of 41")
        XCTAssertEqual(card.spent, "Opus 5.5 · $1.42 so far")
        XCTAssertEqual(card.spentShort, "$1.42 so far")
        XCTAssertEqual(card.progress ?? 0, 0.756, accuracy: 0.001)
        XCTAssertEqual(card.startedAt, Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(card.spoken, "Fix share-sheet crash. Running tests · 31 of 41. Opus 5.5 · $1.42 so far")
        // The Mac's own words when there are none of the owner's.
        let plain = LiveCard(State(title: "Eden Code · askeden", status: "Working", detail: "Editing parser.py", updatedAt: 1), session: 5, words: nil)
        XCTAssertEqual(plain.step, "Editing parser.py")
        XCTAssertEqual(plain.spent, "")
        XCTAssertNil(plain.progress)
    }

    // MARK: - The notification (where no Live Activity shows the ask)

    func testTheAskNotificationHasAllowDenyAndReplyInstead() throws {
        let categories = EdenCodeNotifications.categories()
        let ask = try XCTUnwrap(categories.first { $0.identifier == "EDEN_CODE_CODE_APPROVAL" })
        XCTAssertEqual(ask.actions.map(\.identifier), ["ALLOW", "DENY", "DENY_REASON"])
        XCTAssertEqual(ask.actions.map(\.title), ["Allow", "Deny", "Reply instead…"])
        XCTAssertTrue(ask.actions[0].options.contains(.authenticationRequired))  // Face ID first
        XCTAssertTrue(ask.actions[1].options.contains(.destructive))
        XCTAssertFalse(ask.actions[1].options.contains(.authenticationRequired))  // Deny works locked
        XCTAssertTrue(ask.actions[2] is UNTextInputNotificationAction)
        XCTAssertTrue(ask.actions[2].options.contains(.authenticationRequired))  // a reply steers it
        XCTAssertEqual(ask.hiddenPreviewsBodyPlaceholder, "Eden Code needs your OK")
        XCTAssertTrue(categories.contains { $0.identifier == "EDEN_CODE_HEADSUP" })
        // An ask only the Mac may allow (Touch ID there): Deny and Reply instead… only.
        let macOnly = try XCTUnwrap(categories.first { $0.identifier == "EDEN_CODE_CODE_MAC_ONLY" })
        XCTAssertEqual(macOnly.actions.map(\.identifier), ["DENY", "DENY_REASON"])
        XCTAssertFalse(macOnly.actions[0].options.contains(.authenticationRequired))
        XCTAssertTrue(macOnly.actions[1].options.contains(.authenticationRequired))
    }

    private let edenCodePush: [AnyHashable: Any] = [
        "aps": ["alert": ["title": "Eden Code in askeden wants to run a command", "body": "Answer here or on your Mac."],
                "category": "EDEN_CODE_CODE_APPROVAL", "mutable-content": 1],
        "eden_code": ["kind": "code_approval", "id": "c0ffee000001", "at": 1_800_000_000, "task_id": 6,
                      "choices": [["id": "allow", "label": "Yes"], ["id": "always", "label": "Yes, and don't ask again"],
                                  ["id": "deny", "label": "No, and tell Claude what to do differently"]]],
    ]

    func testEdenCodesPushIsRead() throws {
        // Eden Code's Mac puts its part under "eden_code" (Eden Secretary's under "jarvis").
        let push = try XCTUnwrap(JarvisPush(userInfo: edenCodePush))
        XCTAssertEqual(push.kind, .codeApproval)
        XCTAssertEqual(push.id, "c0ffee000001")
        XCTAssertEqual(push.taskID, 6)
        XCTAssertEqual(push.choices.map(\.id), ["allow", "always", "deny"])
        XCTAssertTrue(push.isApproval)
        let allow = try XCTUnwrap(NotificationActionHandler.request(actionIdentifier: "ALLOW", text: nil, userInfo: edenCodePush))
        XCTAssertEqual(allow.id, "c0ffee000001")
        XCTAssertEqual(allow.sent, ApprovalResponse.Sent(choice: "allow", feedback: nil))
        let reply = try XCTUnwrap(NotificationActionHandler.request(actionIdentifier: "DENY_REASON", text: "Use the staging database", userInfo: edenCodePush))
        XCTAssertEqual(reply.sent, ApprovalResponse.Sent(choice: "deny", feedback: "Use the staging database"))
    }

    func testTheNotificationExtensionShowsTheOwnersWords() {
        let key = Sealed.key(tokenHash: String(repeating: "ab", count: 32))
        let content = UNMutableNotificationContent()
        content.title = "Eden Code in askeden wants to run a command"
        content.body = "Answer here or on your Mac."
        var info = edenCodePush
        var part = info["eden_code"] as? [String: Any] ?? [:]
        part["sealed"] = "AAAAAAAAAAAAAAAAgf+/A1H0iyg/C8RKgoY5SgxPp6Cj0cigIXBvbNDD2A9N5IVeHtMEOLwRGECVcyAMDDao3ybN8SF42Iq1IZ8zG0Tl1KKjxej47AigcKnelFGKiVlrg6Sj0CSaC8cLXbdzisJg+RcwHASZaS4PdFvSpmdquhYJl0L7+llaicNyzt8Bo1ZE0/5EFpEgeY/yoSey3FKGxw=="
        info["eden_code"] = part
        content.userInfo = info
        SealedNotification.apply(to: content, keys: { [] })
        XCTAssertEqual(content.title, "Eden Code in askeden wants to run a command")  // no key: as it came
        SealedNotification.apply(to: content, keys: { [key] })
        XCTAssertEqual(content.title, "Passkey sign-in needs your OK")
        XCTAssertEqual(content.body, "Run a database migration on your Mac.\nwrangler d1 migrations apply eden --remote")
    }

    // MARK: - The answers

    func testDenyAndStopAnswerTheMacFromTheLockScreen() async throws {
        let mac = Recorder()
        LockScreen.backendsForTests = [mac]
        let denied = try await LockScreen.handle(.deny(card: "c1", choice: "deny", session: 6))
        let stopped = try await LockScreen.handle(.stop(session: 5))
        XCTAssertEqual(denied, .done)
        XCTAssertEqual(stopped, .done)
        let calls = await mac.calls
        XCTAssertEqual(calls, ["answer c1 deny", "stop 5"])
    }

    func testAllowAnswersOnlyWhenThePhoneIsUnlockedElseTheAppOpens() async throws {
        let mac = Recorder()
        LockScreen.backendsForTests = [mac]
        DeviceLock.unlockedForTests = false
        let locked = try await LockScreen.handle(.allow(card: "c1", choice: "allow", session: 6))
        XCTAssertEqual(locked, .openApp(session: 6))
        var calls = await mac.calls
        XCTAssertEqual(calls, [])  // nothing allowed while locked
        DeviceLock.unlockedForTests = true
        let unlocked = try await LockScreen.handle(.allow(card: "c1", choice: "allow", session: 6))
        XCTAssertEqual(unlocked, .done)
        calls = await mac.calls
        XCTAssertEqual(calls, ["answer c1 allow"])
    }

    /// R2-63: a card that asks Face ID in the app (a command, an "always") isn't allowed from
    /// the Lock Screen on an unlocked phone alone: the app opens on it (the Live Activity), or a
    /// notification says to open it (the banner's Allow). A plain one still goes.
    func testAllowOnACardThatAsksFaceIDOpensTheApp() async throws {
        let mac = Recorder()
        let command = PhoneCard(approval: Approval(id: "c0ffee000001", question: "Run a command", detail: "$ rm -rf build",
                                                   choices: Approval.defaultChoices, source: .code, taskID: 6), faceID: true, tool: "Bash")
        let edit = PhoneCard(approval: Approval(id: "e1", question: "Edit a file", detail: "src/app.ts",
                                                choices: Approval.defaultChoices, source: .code, taskID: 7), tool: "Edit")
        await mac.setArchives(true, home: PhoneHome(attention: [command, edit]))
        LockScreen.backendsForTests = [mac]
        LockScreen.inFrontForTests = false  // (the banner answered in the background: no Face ID can ask)
        DeviceLock.unlockedForTests = true
        let allowID = try XCTUnwrap(command.yesChoices.first { !command.isStanding($0) }?.id)
        let outcome = try await LockScreen.handle(.allow(card: command.id, choice: allowID, session: 6))
        XCTAssertEqual(outcome, .openApp(session: 6), "a command was allowed without Face ID")
        await LockScreen.answer(action: NotificationCategories.allow, text: nil, userInfo: edenCodePush)
        var calls = await mac.calls
        XCTAssertFalse(calls.contains { $0.hasPrefix("answer c0ffee000001") }, "the banner's Allow skipped Face ID: \(calls)")
        let editAllow = try XCTUnwrap(edit.yesChoices.first { !edit.isStanding($0) }?.id)
        let plain = try await LockScreen.handle(.allow(card: "e1", choice: editAllow, session: 7))
        XCTAssertEqual(plain, .done)
        calls = await mac.calls
        XCTAssertEqual(calls.last, "answer e1 \(editAllow)")
    }

    /// R2-63 (Exterminator 57142e6a): the notification's Allow takes the same check as the
    /// app's card. iOS asks for the phone to be unlocked first (.authenticationRequired), and the
    /// handler checks again: on a locked phone nothing goes; on a card that asks Face ID, the
    /// app's own check (OwnerCheck) runs when the app is in front, and the yes goes only once it
    /// says yes; in the background, where Face ID can't ask, nothing goes and the check isn't
    /// tried (a notification says to open the app).
    func testANotificationsAllowTakesTheSameCheckAsTheAppsCard() async throws {
        let ask = try XCTUnwrap(EdenCodeNotifications.categories().first { $0.identifier == EdenCodeNotifications.codeApproval })
        let allow = try XCTUnwrap(ask.actions.first { $0.identifier == NotificationCategories.allow })
        XCTAssertTrue(allow.options.contains(.authenticationRequired))

        let mac = Recorder()
        let command = PhoneCard(approval: Approval(id: "c0ffee000001", question: "Run a command", detail: "$ rm -rf build",
                                                   choices: Approval.defaultChoices, source: .code, taskID: 6), faceID: true, tool: "Bash")
        await mac.setArchives(true, home: PhoneHome(attention: [command]))
        LockScreen.backendsForTests = [mac]
        let said = Said()
        func answers() async -> [String] { await mac.calls.filter { $0.hasPrefix("answer") } }

        // Locked (whatever iOS let through): nothing goes, not even a card that asks no Face
        // ID, and Face ID isn't asked.
        let edit = PhoneCard(approval: Approval(id: "e1", question: "Edit a file", detail: "src/app.ts",
                                                choices: Approval.defaultChoices, source: .code, taskID: 7), tool: "Edit")
        await mac.setArchives(true, home: PhoneHome(attention: [command, edit]))
        var editPush = edenCodePush
        var fields = try XCTUnwrap(editPush["eden_code"] as? [String: Any])
        fields["id"] = "e1"
        editPush["eden_code"] = fields
        DeviceLock.unlockedForTests = false
        LockScreen.inFrontForTests = true
        LockScreen.ownerCheckForTests = { said.reasons.append($0); return true }
        await LockScreen.answer(action: NotificationCategories.allow, text: nil, userInfo: edenCodePush)
        await LockScreen.answer(action: NotificationCategories.allow, text: nil, userInfo: editPush)
        var sent = await answers()
        XCTAssertEqual(sent, [], "Allow went from a locked phone")
        XCTAssertEqual(said.reasons, [])

        // Unlocked, the app in front: the card's check asks; a no sends nothing.
        DeviceLock.unlockedForTests = true
        LockScreen.ownerCheckForTests = { said.reasons.append($0); return false }
        await LockScreen.answer(action: NotificationCategories.allow, text: nil, userInfo: edenCodePush)
        sent = await answers()
        XCTAssertEqual(sent, [], "Allow went though Face ID said no")
        XCTAssertEqual(said.reasons.count, 1, "the notification's Allow didn't ask the card's Face ID")

        // Face ID says yes: the yes goes, once.
        LockScreen.ownerCheckForTests = { said.reasons.append($0); return true }
        await LockScreen.answer(action: NotificationCategories.allow, text: nil, userInfo: edenCodePush)
        sent = await answers()
        XCTAssertEqual(sent, ["answer c0ffee000001 allow"])

        // In the background Face ID can't ask: nothing goes, and it isn't tried.
        LockScreen.inFrontForTests = false
        await LockScreen.answer(action: NotificationCategories.allow, text: nil, userInfo: edenCodePush)
        sent = await answers()
        XCTAssertEqual(sent, ["answer c0ffee000001 allow"], "a background Allow went without Face ID")
        XCTAssertEqual(said.reasons.count, 2)
    }

    func testANotificationsReplyInsteadIsANoWithWhatToDo() async throws {
        let mac = Recorder()
        LockScreen.backendsForTests = [mac]
        await LockScreen.answer(action: "DENY_REASON", text: "Use the staging database", userInfo: edenCodePush)
        let calls = await mac.calls
        XCTAssertEqual(calls, ["answer c0ffee000001 deny"])
    }

    func testAGoneCardIsSaidSoAndAnUnreachableMacIsTriedAgain() async {
        LockScreen.backendsForTests = []  // no Mac has it up
        do {
            try await LockScreen.answer(card: "c1", choice: "deny", feedback: nil, session: nil)
            XCTFail("no Mac took it")
        } catch {
            XCTAssertEqual(error as? LockScreenActions.Problem, .gone)
        }
        // A Mac that can't be reached (nothing listens on port 9 here): the words say so.
        let unreachable = JarvisAPI(baseURL: URL(string: "https://127.0.0.1:9")!, token: "t", fingerprint: String(repeating: "ab", count: 32))
        LockScreen.backendsForTests = [LiveBackend(api: unreachable)]
        do {
            try await LockScreen.answer(card: "c1", choice: "deny", feedback: nil, session: nil)
            XCTFail("the Mac can't be reached")
        } catch LockScreenActions.Problem.failed(let words) {
            XCTAssertFalse(words.isEmpty)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testACardThatLaunchesTheAppOpensItsSessionOnceTheStoreIsThere() {
        // Allow on a locked phone opens the app on the session: the app may only be starting,
        // its store not there yet (the notification delegate is set first, at launch).
        let registrar = PushRegistrar.shared
        let kept = registrar.store
        defer { registrar.store = kept }
        registrar.store = nil
        LockScreen.show(session: 6)
        let store = EdenCodeStore()
        XCTAssertNil(store.openSession)
        registrar.start(store: store)
        XCTAssertEqual(store.openSession, 6)
        // Once only.
        let later = EdenCodeStore()
        registrar.start(store: later)
        XCTAssertNil(later.openSession)
    }

    func testTheIntentsAskForTheRightUnlock() {
        XCTAssertEqual(AllowAskIntent.authenticationPolicy, .requiresAuthentication)
        XCTAssertEqual(DenyAskIntent.authenticationPolicy, .alwaysAllowed)
        XCTAssertEqual(StopSessionIntent.authenticationPolicy, .alwaysAllowed)
    }

    func testTheAppShowsEachSessionWithTheMacsStateAndEndsItWithItsReceipt() async throws {
        try XCTSkipUnless(ActivityAuthorizationInfo().areActivitiesEnabled, "Live Activities are off here")
        for activity in Activity<JarvisActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        defer { Task { for activity in Activity<JarvisActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) } } }
        let mac = DemoBackend()  // (its Live Activity states are the mockup's)
        let live = EdenLiveActivities()
        let working = PhoneSummary(id: 5, title: "Fix share-sheet crash", project: "askeden", status: .working)
        let asking = PhoneSummary(id: 6, title: "Passkey sign-in", project: "askeden", status: .needsYou)
        let finishing = PhoneSummary(id: 4, title: "Chat list redesign", project: "eden messenger", status: .working)
        await live.sync([working, asking, finishing], enabled: true, api: nil, backend: mac)
        var shown = Dictionary(uniqueKeysWithValues: Activity<JarvisActivityAttributes>.activities.map { ($0.attributes.itemID, $0) })
        XCTAssertEqual(Set(shown.keys), ["4", "5", "6"])
        let ask = try XCTUnwrap(shown["6"]?.content.state)
        XCTAssertEqual(ask.ask?.id, "c-migrate")
        XCTAssertEqual(ask.words?.command, "wrangler d1 migrations apply eden --remote")
        XCTAssertEqual(shown["5"]?.content.state.done, 31)
        XCTAssertEqual(shown["5"]?.content.state.words?.step, "Running tests")
        // The turn is over on the Mac: its activity ends with the receipt (and stays a while).
        await live.sync([working, asking], enabled: true, api: nil, backend: mac)
        shown = Dictionary(uniqueKeysWithValues: Activity<JarvisActivityAttributes>.activities.map { ($0.attributes.itemID, $0) })
        let ended = try XCTUnwrap(shown["4"])
        XCTAssertEqual(ended.activityState, .ended)
        XCTAssertEqual(ended.content.state.receipt?.tests, "18 tests passed")
        // Answered: the ask goes from its activity at the next look.
        _ = try await mac.answer(card: "c-migrate", choice: "deny", feedback: nil)
        await live.sync([working, PhoneSummary(id: 6, title: "Passkey sign-in", project: "askeden", status: .working)],
                        enabled: true, api: nil, backend: mac)
        // (an update's content lands a moment after it's sent)
        await eventually("the ask gone from its card") {
            guard let state = Activity<JarvisActivityAttributes>.activities.first(where: { $0.attributes.itemID == "6" })?.content.state else { return false }
            return state.ask == nil && !state.needsYou
        }
    }

    func testTheDemoHasTheMockupsLockScreen() async throws {
        let demo = DemoBackend()
        let states = try await demo.liveStates(ids: [4, 5, 6, 7, 99])
        XCTAssertEqual(Set(states.keys), ["code:4", "code:5", "code:6", "code:7"])
        let ask = try XCTUnwrap(states["code:6"])
        XCTAssertEqual(ask.state.ask?.id, "c-migrate")
        XCTAssertEqual(ask.state.words?.command, "wrangler d1 migrations apply eden --remote")
        XCTAssertTrue(states["code:4"]?.ended ?? false)
        _ = try await demo.answer(card: "c-migrate", choice: "deny", feedback: nil)
        let after = try await demo.liveStates(ids: [6])
        XCTAssertNil(after["code:6"]?.state.ask)
        XCTAssertFalse(after["code:6"]?.state.needsYou ?? true)
    }

    func testAMacThatRefusesTheAnswerIsSaidSoAndAGoneCardIsNotTriedAgain() async throws {
        // The Mac has it but won't take a yes from the phone (only the Mac may allow it): its words.
        let mac = Recorder()
        await mac.failAnswers(.rejected("Answer this one on your Mac: it needs Touch ID there."))
        LockScreen.backendsForTests = [mac]
        do {
            try await LockScreen.answer(card: "c1", choice: "allow", feedback: nil, session: nil)
            XCTFail("the Mac refused it")
        } catch {
            XCTAssertEqual(error as? LockScreenActions.Problem, .refused("Answer this one on your Mac: it needs Touch ID there."))
        }
        // Answered at the Mac already (404): gone, not "your Mac didn't get it".
        await mac.failAnswers(.gone("That card isn’t up any more."))
        do {
            try await LockScreen.answer(card: "c1", choice: "deny", feedback: nil, session: nil)
            XCTFail("the card is gone")
        } catch {
            XCTAssertEqual(error as? LockScreenActions.Problem, .gone)
        }
        // A second Mac that has it still takes it.
        let other = Recorder()
        LockScreen.backendsForTests = [mac, other]
        try await LockScreen.answer(card: "c1", choice: "deny", feedback: nil, session: nil)
        let calls = await other.calls
        XCTAssertEqual(calls, ["answer c1 deny"])
    }

    /// Until the condition holds (an activity's content lands a moment after its update).
    private func eventually(_ what: String, timeout: TimeInterval = 5, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Timed out waiting for \(what)")
    }

    func testAnActivityOverHereIsToldToTheMacAndANewTurnClearsItsReceipt() async throws {
        try XCTSkipUnless(ActivityAuthorizationInfo().areActivitiesEnabled, "Live Activities are off here")
        for activity in Activity<JarvisActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        defer { Task { for activity in Activity<JarvisActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) } } }
        let mac = DemoBackend()
        let live = EdenLiveActivities()
        let told = Told()
        live.unregister = { _, key in await told.add(key) }
        // (a Mac nothing listens at: the tokens it would get go nowhere)
        let api = JarvisAPI(baseURL: URL(string: "https://127.0.0.1:9")!, token: "t", fingerprint: String(repeating: "ab", count: 32))
        let working = PhoneSummary(id: 5, title: "Fix share-sheet crash", project: "askeden", status: .working)
        func cards() -> [Activity<JarvisActivityAttributes>] {
            Activity<JarvisActivityAttributes>.activities.filter { $0.attributes.itemID == "5" }
        }
        await live.sync([working], enabled: true, api: api, backend: mac)
        XCTAssertEqual(cards().filter(EdenLiveActivities.isLive).count, 1)
        // Stopped: its card ends here with the receipt (for a while), and the Mac is told it's
        // over, so the Mac notifies about this session again.
        _ = try await mac.stop(id: 5)
        let stopped = PhoneSummary(id: 5, title: "Fix share-sheet crash", project: "askeden", status: .idle)
        await live.sync([stopped], enabled: true, api: api, backend: mac)
        await eventually("the Mac told it's over") { told.keys == ["code:5"] }
        XCTAssertEqual(cards().first?.activityState, .ended)
        await eventually("its receipt") { cards().first?.content.state.receipt?.outcome == "stopped" }
        // Looked at again: the receipt isn't ended again (its 15 minutes would start over).
        await live.sync([stopped], enabled: true, api: api, backend: mac)
        XCTAssertEqual(cards().count, 1)
        // A new turn: its card takes the receipt's place.
        await live.sync([working], enabled: true, api: api, backend: mac)
        XCTAssertEqual(cards().filter(EdenLiveActivities.isLive).count, 1)
        await eventually("the last turn's receipt cleared") { cards().count == 1 }
        // Live Activities turned off in the app: gone at once, and the Mac told (and no more
        // starts by push), so it notifies.
        await live.sync([working], enabled: false, api: api, backend: mac)
        await eventually("the Mac told they're off") { told.keys.sorted() == ["code:5", "code:5", "start"] }
        await eventually("gone at once") { cards().isEmpty }
    }

    #if DEBUG
    /// The demo's notification for the UI tests: -EDENCODENotifyDemo YES, or a number (its delay
    /// in seconds). A number read as a flag was NO, and the notification never came.
    func testTheNotificationDemoTakesYesOrItsDelay() {
        defer { UserDefaults.standard.removeObject(forKey: "EDENCODENotifyDemo") }
        UserDefaults.standard.set("20", forKey: "EDENCODENotifyDemo")
        XCTAssertTrue(EdenDebug.notifyDemo)
        XCTAssertEqual(EdenDebug.notifyDelay, 20)
        UserDefaults.standard.set("YES", forKey: "EDENCODENotifyDemo")
        XCTAssertTrue(EdenDebug.notifyDemo)
        XCTAssertEqual(EdenDebug.notifyDelay, 4)
        UserDefaults.standard.removeObject(forKey: "EDENCODENotifyDemo")
        XCTAssertFalse(EdenDebug.notifyDemo)
    }

    /// What iOS shows when the ask's notification is held down, checked in code. (The UI test
    /// that held it down on the simulator never passed: in its run of 2026-11-11 18:45 the
    /// notification reached the Lock Screen, and XCUITest's press of 1.3 s slid the cell to its
    /// Open button instead of opening it; in later runs it never reached the Lock Screen. A
    /// real iPhone settles it: hold the ask's notification on the Lock Screen, see Allow, Deny
    /// and Reply instead…, and Allow asks for Face ID first.)
    func testTheDemosAskNotificationIsTheMacsAskWithItsActions() throws {
        let content = LockScreenDemo.askContent()
        XCTAssertEqual(content.categoryIdentifier, "EDEN_CODE_CODE_APPROVAL")
        XCTAssertEqual(content.title, "Passkey sign-in needs your OK")
        XCTAssertEqual(content.threadIdentifier, "code-6")
        // Each action answers the Mac's card the notification is for.
        let allow = try XCTUnwrap(NotificationActionHandler.request(actionIdentifier: "ALLOW", text: nil, userInfo: content.userInfo))
        XCTAssertEqual(allow.id, DemoBackend.migrationCard.id)
        XCTAssertEqual(allow.sent.feedback, nil)
        let deny = try XCTUnwrap(NotificationActionHandler.request(actionIdentifier: "DENY", text: nil, userInfo: content.userInfo))
        XCTAssertEqual(deny.id, DemoBackend.migrationCard.id)
        XCTAssertNotEqual(deny.sent.choice, allow.sent.choice)
        let reply = try XCTUnwrap(NotificationActionHandler.request(actionIdentifier: "DENY_REASON", text: "Use staging",
                                                                    userInfo: content.userInfo))
        XCTAssertEqual(reply.sent.feedback, "Use staging")
        XCTAssertNil(NotificationActionHandler.request(actionIdentifier: UNNotificationDefaultActionIdentifier, text: nil,
                                                       userInfo: content.userInfo), "a tap isn't an answer")
    }
    #endif

    /// The categories iOS holds for the app once it has launched (the test host is the app):
    /// the ask's Allow (Face ID first), Deny (works locked) and Reply instead… (typed, unlocked).
    func testIOSHoldsTheAsksActionsOnceTheAppHasLaunched() async throws {
        EdenCodeNotifications.register(idiom: .phone)
        var held: Set<UNNotificationCategory> = []
        for _ in 0..<20 {
            held = await UNUserNotificationCenter.current().notificationCategories()
            if held.contains(where: { $0.identifier == "EDEN_CODE_CODE_APPROVAL" }) { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let ask = try XCTUnwrap(held.first { $0.identifier == "EDEN_CODE_CODE_APPROVAL" }, "iOS has no ask category")
        XCTAssertEqual(ask.actions.map(\.title), ["Allow", "Deny", "Reply instead…"])
        XCTAssertEqual(ask.actions.map { $0.options.contains(.authenticationRequired) }, [true, false, true])
        XCTAssertTrue(ask.actions[1].options.contains(.destructive))
        XCTAssertTrue(ask.actions[2] is UNTextInputNotificationAction)
        let macOnly = try XCTUnwrap(held.first { $0.identifier == "EDEN_CODE_CODE_MAC_ONLY" })
        XCTAssertEqual(macOnly.actions.map(\.title), ["Deny", "Reply instead…"])
    }
}

/// What the Mac was told (the activities over here).
@MainActor
private final class Told {
    var keys: [String] = []
    func add(_ key: String) { keys.append(key) }
}
