import XCTest

/// The Lock Screen and the Dynamic Island on the demo (the iPhone redesign's 4 A and 7 B,
/// 2026-11-11): the demo's Live Activities as the mockup has them (-EDENCODELiveDemo: Passkey
/// sign-in asks, two sessions run their tests, Chat list redesign is done), Deny answered
/// right on the Lock Screen, Stop on a working one, the island compact and opened, and the
/// ask's notification held down with Allow, Deny and Reply instead…. Screenshots at the
/// mockups' moments (EDEN_SHOTS). Each test leaves the phone unlocked.
final class LockScreenUITests: EdenUITestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func tearDown() {
        unlock()
        super.tearDown()
    }

    private func lock() {
        let press = NSSelectorFromString("pressLockButton")
        if XCUIDevice.shared.responds(to: press) { XCUIDevice.shared.perform(press) }
        pause(1.5)
    }

    /// Shows the Lock Screen with `words` on it: woken once if they aren't in sight yet (no
    /// passcode in the simulator, so a second press would unlock it).
    @discardableResult
    private func lockScreen(showing words: String, timeout: TimeInterval = 15) -> Bool {
        if onLockScreen(words).waitForExistence(timeout: 4) { return true }
        XCUIDevice.shared.press(.home)
        return onLockScreen(words).waitForExistence(timeout: timeout)
    }

    private func unlock() {
        for _ in 0..<2 {
            XCUIDevice.shared.press(.home)
            pause(1)
        }
    }

    private func onLockScreen(_ words: String) -> XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    func testTheLockScreenAsksWorksAndSaysWhatsDone() {
        launch("session:5", ["-EDENCODELiveDemo", "all"])
        pause(5)  // (the four activities start one after another)
        lock()
        XCTAssertTrue(lockScreen(showing: "Passkey sign-in"), "the ask's Live Activity is on the Lock Screen")
        XCTAssertTrue(onLockScreen("wrangler d1 migrations apply eden --remote").exists, "with its command in view")
        XCTAssertTrue(onLockScreen("Fix share-sheet crash").exists)
        XCTAssertTrue(onLockScreen("Running tests · 31 of 41").exists)
        XCTAssertTrue(onLockScreen("Chat list redesign is done").exists)
        shot("lockscreen-07b1-light")

        // Deny right on the Lock Screen (no unlock needed): the ask goes, the session carries on.
        let deny = springboard.buttons["Deny"].firstMatch
        XCTAssertTrue(deny.waitForExistence(timeout: 5))
        XCTAssertTrue(springboard.buttons["Allow"].firstMatch.exists)
        deny.tap()
        wait("the ask answered from the Lock Screen", timeout: 20) { !self.onLockScreen("Needs your OK").exists }
        XCTAssertTrue(onLockScreen("Passkey sign-in").exists, "its activity carries on, working")
        shot("lockscreen-after-deny")
    }

    func testStopOnTheLockScreenStopsTheSession() {
        launch("session:5", ["-EDENCODELiveDemo", "working"])
        pause(3)
        lock()
        XCTAssertTrue(lockScreen(showing: "Fix share-sheet crash"))
        let stop = springboard.buttons["Stop Fix share-sheet crash"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "Stop has its own VoiceOver words")
        stop.tap()
        wait("the stopped session's receipt", timeout: 20) { self.onLockScreen("Fix share-sheet crash stopped").exists }
        shot("lockscreen-after-stop")
    }

    func testTheDynamicIslandShowsTheTimeAndOpensToTheStepOrTheAsk() {
        launch("session:5", ["-EDENCODELiveDemo", "working"])
        pause(3)
        XCUIDevice.shared.press(.home)  // another app: the island takes it
        pause(2.5)
        shot("island-07b2-compact")
        // Touch and hold: the step, the cost so far, Stop.
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 30)).press(forDuration: 1.2)
        pause(1.5)
        shot("island-07b2-expanded-working")
        XCTAssertTrue(onLockScreen("Running tests · 31 of 41").exists || onLockScreen("Fix share-sheet crash").exists)
        XCUIDevice.shared.press(.home)
        pause(1)

        app.terminate()
        launch("session:6", ["-EDENCODELiveDemo", "asking"])
        pause(3)
        XCUIDevice.shared.press(.home)
        pause(2.5)
        shot("island-07b2-compact-asking")
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 30)).press(forDuration: 1.2)
        pause(1.5)
        shot("island-07b2-expanded-asking")
        XCTAssertTrue(onLockScreen("Can I add the passkeys table?").exists, "the opened island asks, with Deny and Allow")
        XCUIDevice.shared.press(.home)
    }

    func testTheAskNotificationHeldDownHasAllowDenyAndReplyInstead() {
        launch("session:5", ["-EDENCODENotifyDemo", "YES"])
        // Notifications, once (the demo asks for them only here).
        let allow = springboard.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        lock()
        pause(4)  // (it comes four seconds after launch)
        XCTAssertTrue(lockScreen(showing: "Passkey sign-in needs your OK"), "the ask's notification is on the Lock Screen")
        let note = onLockScreen("Passkey sign-in needs your OK")
        shot("notification-04a2-arrived")
        note.press(forDuration: 1.3)
        pause(1.5)
        XCTAssertTrue(springboard.buttons["Allow"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(springboard.buttons["Deny"].firstMatch.exists)
        XCTAssertTrue(springboard.buttons["Reply instead…"].firstMatch.exists)
        shot("notification-04a2-held")
        springboard.buttons["Deny"].firstMatch.tap()
        pause(2)
    }
}
