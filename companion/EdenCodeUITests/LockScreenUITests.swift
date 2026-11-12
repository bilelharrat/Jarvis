import XCTest

/// The Lock Screen and the Dynamic Island on the demo (the iPhone redesign's 4 A and 7 B,
/// 2026-11-11): the demo's Live Activities as the mockup has them (-EDENCODELiveDemo: Passkey
/// sign-in asks, two sessions run their tests, Chat list redesign is done), Deny answered
/// right on the Lock Screen, Stop on a working one, the receipt, the island compact and
/// opened, and the ask's notification held down with Allow, Deny and Reply instead….
/// Screenshots at the mockups' moments (EDEN_SHOTS). Each test leaves the phone unlocked.
///
/// iOS asks about Live Activities on the Lock Screen, under the first card: "Allow Live
/// Activities from Eden Code?" (Allow) or "Do you want to continue to allow Live Activities
/// from Eden Code?" (Always Allow). The tests answer yes there, never with the card's own
/// buttons. iOS draws the cards in its own widget service, slowly on a busy Mac: the tests
/// wait for the words they need, looking every few seconds (each look is a snapshot of the
/// whole Lock Screen), and check each kind of card on its own (several from one app can
/// sit in a stack, where only the top one is read).
final class LockScreenUITests: EdenUITestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func tearDown() {
        unlock()
        super.tearDown()
    }

    /// Locks the phone, then wakes it on the Lock Screen (no passcode in the simulator: one
    /// press wakes it, a second would unlock it).
    private func lockAndWake() {
        let press = NSSelectorFromString("pressLockButton")
        if XCUIDevice.shared.responds(to: press) { XCUIDevice.shared.perform(press) }
        pause(1.5)
        XCUIDevice.shared.press(.home)
        pause(2)
    }

    private func unlock() {
        for _ in 0..<2 {
            XCUIDevice.shared.press(.home)
            pause(1)
        }
    }

    /// Waits for `words` on the Lock Screen, saying yes to iOS's own question meanwhile.
    @discardableResult
    private func lockScreen(showing words: String, timeout: TimeInterval = 90) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while true {
            if onLockScreen(words).exists { return true }
            answerIOS()
            if Date() > end { return false }
            pause(3)
        }
    }

    /// iOS's question about Live Activities, answered yes (its buttons, not a card's). True
    /// when it was up.
    @discardableResult
    private func answerIOS() -> Bool {
        let always = springboard.buttons["Always Allow"].firstMatch
        if always.exists && always.isHittable {
            always.tap()
            pause(2)
            return true
        }
        let allow = springboard.buttons.matching(identifier: "swipe-action-button-identifier")
            .matching(NSPredicate(format: "label == 'Allow'")).firstMatch
        if allow.exists && allow.isHittable {
            allow.tap()
            pause(2)
            return true
        }
        return false
    }

    /// Opens the stack the app's cards make on the Lock Screen (a tap on it), unless it's open.
    private func openTheStack() {
        guard !springboard.buttons["Show less"].exists else { return }
        onLockScreen("Passkey sign-in").tap()
        pause(2)
        answerIOS()
    }

    private func onLockScreen(_ words: String) -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// A button on a Live Activity (never iOS's own question's).
    private func cardButton(_ label: String) -> XCUIElement {
        springboard.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'swipe-action-button-identifier'", label)).firstMatch
    }

    /// Starts the demo with `mode`'s Live Activities and shows them on the Lock Screen, its
    /// card saying `words` (iOS's question answered on the way).
    private func onTheLockScreen(_ mode: String, open: String = "session:5", showing words: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        launch(open, ["-EDENCODELiveDemo", mode])
        pause(4)  // (the activities start one after another, 0.3 s apart)
        lockAndWake()
        XCTAssertTrue(lockScreen(showing: words), "no card saying “\(words)” on the Lock Screen", file: file, line: line)
        // iOS's question can still be up under the first card once its words show, and the
        // cards' buttons wait for it (a Deny tapped then did nothing): answered first.
        if answerIOS() {
            XCTAssertTrue(lockScreen(showing: words), "no card saying “\(words)” on the Lock Screen", file: file, line: line)
        }
    }

    // (The island's test first by name: on a fresh simulator, iOS's question comes up there.)
    func testIslandShowsTheTimeAndOpensToTheStepOrTheAsk() {
        // The card on the Lock Screen first: iOS shows a new app's activities once it's said yes.
        onTheLockScreen("working", showing: "Opus 5.5 · $1.42 so far")
        unlock()  // (to the Home Screen, the app behind it: the island takes its activity)
        pause(4)
        shot("island-07b2-compact")
        // Touch and hold: the step, the cost so far, Stop.
        let island = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 30))
        island.press(forDuration: 1.2)
        pause(2)
        shot("island-07b2-expanded-working")
        XCTAssertTrue(onLockScreen("Running tests · 31 of 41").exists || onLockScreen("Fix share-sheet crash").exists,
                      "the opened island says the session and its step")
        XCUIDevice.shared.press(.home)
        pause(1)

        app.terminate()
        launch("session:6", ["-EDENCODELiveDemo", "asking"])
        pause(4)
        XCUIDevice.shared.press(.home)
        pause(4)
        shot("island-07b2-compact-asking")
        island.press(forDuration: 1.2)
        pause(2)
        shot("island-07b2-expanded-asking")
        XCTAssertTrue(onLockScreen("Can I add the passkeys table?").exists, "the opened island asks, with Deny and Allow")
        XCUIDevice.shared.press(.home)
    }

    func testStopOnTheLockScreenStopsTheSession() {
        // (words only the Lock Screen's card says, not the island's)
        onTheLockScreen("working", showing: "Opus 5.5 · $1.42 so far")
        let stop = cardButton("Stop Fix share-sheet crash")
        XCTAssertTrue(stop.exists, "Stop has its own VoiceOver words")
        shot("lockscreen-working")
        stop.tap()
        XCTAssertTrue(lockScreen(showing: "Fix share-sheet crash stopped", timeout: 30), "the stopped session's receipt")
        pause(1.5)  // (iOS draws the new card a moment after its words change)
        shot("lockscreen-after-stop")
    }

    func testTheAskNotificationHeldDownHasAllowDenyAndReplyInstead() {
        // (No Live Activities: the notification is the fallback, 7 A. It comes 20 s after
        // notifications are allowed, so the phone is locked by then: one that comes while the
        // app is in front goes to Notification Center, not the Lock Screen.)
        launch("session:5", ["-EDENCODENotifyDemo", "20", "-EDENCODELiveDemo", "none"])
        // Notifications, once (the demo asks for them only here): the alert's own Allow.
        let allow = springboard.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 25) { allow.tap() }
        lockAndWake()
        let came = lockScreen(showing: "Passkey sign-in needs your OK")
        if !came {
            shot("notification-04a2-missing")
        }
        XCTAssertTrue(came, "the ask's notification is on the Lock Screen")
        shot("notification-04a2-arrived")
        onLockScreen("Passkey sign-in needs your OK").press(forDuration: 1.3)
        pause(2)
        XCTAssertTrue(springboard.buttons["Allow"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(springboard.buttons["Deny"].firstMatch.exists)
        XCTAssertTrue(springboard.buttons["Reply instead…"].firstMatch.exists)
        shot("notification-04a2-held")
        springboard.buttons["Deny"].firstMatch.tap()
        pause(2)
    }

    func testTheLockScreenAsksAndDenyAnswersItThere() {
        onTheLockScreen("all", showing: "Passkey sign-in")
        // The app's four cards stack on the Lock Screen: a tap opens the stack (as the mockup
        // shows them), and a card's buttons act only then (a Deny on the closed stack only
        // opened it).
        openTheStack()
        XCTAssertTrue(lockScreen(showing: "wrangler d1 migrations apply eden --remote"), "the ask's command in view")
        pause(1.5)
        shot("lockscreen-07b1")

        // Deny right on the Lock Screen (no unlock needed): the ask goes, the session carries on.
        let deny = cardButton("Deny")
        XCTAssertTrue(deny.exists)
        XCTAssertTrue(cardButton("Allow").exists)
        deny.tap()
        XCTAssertTrue(lockScreen(showing: "Opus 5.5 · $0.61 so far", timeout: 30), "the ask answered: Passkey sign-in works on")
        XCTAssertFalse(onLockScreen("Needs your OK").exists)
        pause(1.5)
        shot("lockscreen-after-deny")
    }

    func testTheReceiptSaysWhatsDone() {
        onTheLockScreen("done", open: "session:4", showing: "Chat list redesign is done")
        XCTAssertTrue(onLockScreen("Took 9 min · $0.38").exists, "the receipt's time and cost")
        pause(1.5)
        shot("lockscreen-receipt")
    }
}
