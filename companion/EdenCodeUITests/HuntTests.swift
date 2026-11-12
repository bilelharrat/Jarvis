import XCTest

/// A walk through the iPhone's screens on the demo, taking pictures (EDEN_SHOTS) for a person
/// to look at, and writing down what the accessibility audit finds. These don't judge the
/// pictures; the tests beside them check what was fixed.
final class HuntTests: EdenUITestCase {
    func testWalkThroughTheScreens() throws {
        launch("session:5")
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 10))
        shot("hunt-01-session5")

        // The drawer, by a swipe from the left edge, then shut by one to the left.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        // (The drawer's Inbox: "New session" is also the header's ✎.)
        let drawer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Inbox")).firstMatch
        XCTAssertTrue(drawer.waitForExistence(timeout: 5), "the drawer didn't open")
        shot("hunt-02-drawer")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)))
        // (This swipe starts on a row: it shuts the drawer and opens nothing, SwipeUITests.)
        pause(1)
        shot("hunt-03-drawer-shut")

        // A follow-up while it works.
        let field = app.textFields["Message Eden Code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Also add a test for the empty link")
        pause(0.5)
        shot("hunt-04-typing-while-working")
        // (The input box's Queue instead, 5 A: while it works, words typed go in after this step.)
        let keyboardTop = app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY : .greatestFiniteMagnitude
        try XCTUnwrap(app.buttons.matching(NSPredicate(format: "label == 'Queue instead'")).allElementsBoundByIndex
            .first { $0.frame.maxY <= keyboardTop + 1 }).tap()
        pause(1.5)
        shot("hunt-05-sent-while-working")

        // The changes (the first turn's files chip: "2 files +20 −4 ›", which went up with its
        // turn: back to it first), and back by a swipe from the edge.
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "2 files changed")).firstMatch
        for _ in 0..<5 where !(chip.exists && chip.frame.minY > app.frame.height * 0.25 && chip.frame.maxY < app.frame.height * 0.7) {
            app.swipeDown(velocity: .slow)
            pause(0.8)
        }
        chip.tap()
        XCTAssertTrue(app.staticTexts["Changes"].waitForExistence(timeout: 5))
        pause(1)
        shot("hunt-06-changes")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        pause(1.5)
        shot("hunt-07-after-swipe-back")
    }

    func testApprovalAndQueue() throws {
        launch("session:6")
        XCTAssertTrue(element("Run a database migration").waitForExistence(timeout: 10))
        shot("hunt-10-approval")
        app.buttons["Deny"].tap()
        pause(1.5)
        shot("hunt-11-after-not-now")
        app.terminate()

        launch("queue")
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 10))
        app.buttons["Start"].firstMatch.tap()
        pause(2)
        shot("hunt-12-queue-started")
    }

    func testReadBackALongSession() throws {
        launch("session:99")
        XCTAssertTrue(element("Reply 440").waitForExistence(timeout: 10))
        shot("hunt-20-long-open")
        for step in 1...8 {
            app.swipeDown(velocity: .fast)
            pause(1.2)
            shot("hunt-21-long-up-\(step)")
        }
    }

    func testBigText() throws {
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch("session:6", big)
        XCTAssertTrue(element("Run a database migration").waitForExistence(timeout: 10))
        shot("hunt-30-big-approval")
        app.terminate()
        launch("session:5", big)
        pause(2)
        shot("hunt-31-big-session")
        app.terminate()
        launch("drawer:5", big)
        pause(2)
        shot("hunt-32-big-drawer")
        app.terminate()
        launch("changes:5", big)
        pause(2)
        shot("hunt-33-big-changes")
    }

    func testAccessibilityAudit() throws {
        var found: [String] = []
        for screen in ["session:5", "session:6", "drawer:5", "changes:5", "inbox", "queue", "settings", "new"] {
            launch(screen)
            pause(2.5)
            try app.performAccessibilityAudit { issue in
                found.append("\(screen): \(issue.compactDescription) · \(issue.element?.label ?? "-") \(issue.element.map { "\($0.frame)" } ?? "")")
                return true  // (written down, not failed: this walk only looks)
            }
            app.terminate()
        }
        let text = found.joined(separator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = "accessibility-audit"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["EDEN_SHOTS"] {
            try? text.write(toFile: folder + "/accessibility-audit.txt", atomically: true, encoding: .utf8)
        }
        print("AUDIT:\n" + text)
    }
}
