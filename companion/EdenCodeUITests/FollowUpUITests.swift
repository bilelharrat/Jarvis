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
        try phoneLayout()
        launch("session:5")
        let field = app.textFields["Message Eden Code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("Also add a test for the empty link")
        XCTAssertTrue(app.buttons["Steer: send into the running step"].waitForExistence(timeout: 3), "no Steer while it works")
        // (The iPhone's input box, 5 A: beside Steer, Queue instead puts it after this step.)
        try XCTUnwrap(composerButton("Queue instead"), "no Queue instead above the input box").tap()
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
