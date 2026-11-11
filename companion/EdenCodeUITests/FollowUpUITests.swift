import XCTest

/// A follow-up written while the session works (demo: "Fix share-sheet crash" is working).
final class FollowUpUITests: EdenUITestCase {
    /// The input bar's own button (the keyboard's return key is also "send").
    private func composerButton(_ label: String) -> XCUIElement? {
        let keyboard = app.keyboards.firstMatch
        let top = keyboard.exists ? keyboard.frame.minY : .greatestFiniteMagnitude
        return app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
            .first { $0.frame.maxY <= top + 1 }
    }

    func testAQueuedFollowUpSaysSo() throws {
        launch("session:5")
        let field = app.textFields["Message Eden Code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Also add a test for the empty link")
        XCTAssertTrue(app.buttons["Steer: send into the running step"].waitForExistence(timeout: 3), "no Steer while it works")
        try XCTUnwrap(composerButton("Send"), "no Send on the input bar").tap()
        XCTAssertTrue(element("Queued").waitForExistence(timeout: 5), "the message left the input bar without a word")
        shot("followup-1-queued")
        XCTAssertTrue(element("You: Also add a test for the empty link").waitForExistence(timeout: 5))
    }

    func testASteeredFollowUpSaysSo() throws {
        launch("session:5")
        let field = app.textFields["Message Eden Code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Use the other API")
        let steer = app.buttons["Steer: send into the running step"]
        XCTAssertTrue(steer.waitForExistence(timeout: 3))
        steer.tap()
        XCTAssertTrue(element("Steered into the running step").waitForExistence(timeout: 5))
        shot("followup-2-steered")
    }
}
