import XCTest

/// App Review's way in (Eden Code/docs/app-store/review-notes.md): a fresh install with no Mac
/// paired, started the way a Release build starts (no sample data asked for at launch). "Try a
/// demo" on the first screen opens the sample sessions, marked as a demo on every screen; the
/// list, a session, its changes, search and usage all open; Exit demo goes back to pairing.
final class ReviewDemoUITests: EdenUITestCase {
    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
    }

    private var strip: XCUIElement { element("Demo. Sample sessions. Nothing reaches a Mac.") }

    func testTryADemoOnTheFirstScreenShowsTheWholeAppAndExitDemoLeavesIt() throws {
        try phoneLayout()
        let app = XCUIApplication()
        app.launchArguments = ["-EDENCODEReset", "YES", "-edencode.textSteps", "0"]  // (nothing paired: the first screen)
        app.launch()
        self.app = app

        let tryDemo = app.buttons["Try a demo"]
        XCTAssertTrue(tryDemo.waitForExistence(timeout: 15), "no Try a demo on the first screen")
        XCTAssertTrue(element("Sample sessions only. It never connects to a Mac.").exists)
        if !tryDemo.isHittable { app.swipeUp() }
        shot("review-01-first-screen")
        tryDemo.tap()

        // The list of sample sessions, under the demo's strip.
        XCTAssertTrue(row("Passkey sign-in").waitForExistence(timeout: 10), "no sample sessions")
        XCTAssertTrue(strip.exists, "nothing says it's a demo")
        XCTAssertTrue(app.buttons["Exit demo"].exists)
        shot("review-02-sessions")

        // A session, and the changes it made.
        row("Resume after restart").tap()
        let files = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "4 files changed")).firstMatch
        XCTAssertTrue(files.waitForExistence(timeout: 10), "the session didn't open with its changes")
        XCTAssertTrue(strip.exists, "the session doesn't say it's a demo")
        shot("review-03-session")
        files.tap()
        XCTAssertTrue(app.staticTexts["Changes"].waitForExistence(timeout: 10), "Changes didn't open")
        shot("review-04-changes")
        app.buttons["Back to session"].tap()
        let home = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sessions")).firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.tap()

        // Search, over the list.
        let search = app.buttons["Search sessions, chats and code"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "back on the list, no search")
        search.tap()
        let field = app.textFields["Search sessions, chats and code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no search field")
        wait("the keyboard") { self.app.keyboards.firstMatch.exists }
        field.typeText("passkey")
        let found = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "File worker/src/auth/passkey.ts")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10), "the demo's search found nothing")
        shot("review-05-search")
        app.buttons["Close search"].tap()

        // Usage, beside Settings.
        let usage = app.buttons["usage.button"]
        XCTAssertTrue(usage.waitForExistence(timeout: 10))
        usage.tap()
        let today = app.staticTexts["usage.today"]
        XCTAssertTrue(today.waitForExistence(timeout: 10), "Usage didn't open")
        shot("review-06-usage")
        app.buttons["Done"].tap()
        wait("Usage to close") { !today.exists }

        // Out of the demo: back to pairing, nothing of it kept.
        let exit = app.buttons["Exit demo"]
        XCTAssertTrue(exit.waitForExistence(timeout: 10), "no way out of the demo")
        exit.tap()
        XCTAssertTrue(app.buttons["Try a demo"].waitForExistence(timeout: 10), "Exit demo didn't go back to pairing")
        XCTAssertFalse(strip.exists)
        XCTAssertFalse(row("Passkey sign-in").exists, "the demo's sessions stayed")
    }
}
