import XCTest

/// A walk through the iPhone's screens on the demo, taking pictures (EDEN_SHOTS) for a person
/// to look at, and writing down what the accessibility audit finds. These don't judge the
/// pictures; the tests beside them check what was fixed.
final class HuntTests: EdenUITestCase {
    func testWalkThroughTheScreens() throws {
        launch("session:5")
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 10))
        shot("hunt-01-session5")

        // The list, by ‹ (the drawer became the list, 2026-11-11; its edge swipe is
        // HomeUITests'), and the session again from its row.
        app.buttons["Sessions, 1 needs you"].tap()
        let list = app.buttons["Inbox, 2"]
        XCTAssertTrue(list.waitForExistence(timeout: 5), "‹ didn't go back to the list")
        pause(1)
        shot("hunt-02-list")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fix share-sheet crash,")).firstMatch.tap()
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 5))
        pause(1)
        shot("hunt-03-session-again")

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

        // The changes (the first turn's files chip: "4 files +60 −6 ›", which went up with its
        // turn: back to it first), and back by a swipe from the edge.
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "4 files changed")).firstMatch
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
        launch("home", big)
        pause(2)
        shot("hunt-32-big-list")
        app.terminate()
        launch("changes:5", big)
        pause(2)
        shot("hunt-33-big-changes")
    }

    /// The screens the audit walks: each launch's screen and its extra arguments.
    static let auditScreens: [(name: String, open: String, extra: [String])] = [
        ("session:5", "session:5", []), ("session:6", "session:6", []), ("home", "home", []),
        ("changes:5", "changes:5", []), ("inbox", "inbox", []), ("queue", "queue", []),
        ("settings", "settings", []), ("usage", "usage", []), ("newtask", "newtask", []),
        ("search", "search", []), ("search passkey", "search", ["-EDENCODESearch", "passkey"]),
    ]

    /// Apple's audit on each screen, light and then dark (-EDENCODEDark): every finding, under a
    /// count for each screen. With EDEN_SHOTS, each screen's picture and element tree go beside
    /// it, and each finding's long description (the audit names no element for most contrast
    /// findings; the picture and the tree show which words they are).
    func testAccessibilityAudit() throws {
        var found: [String] = [], details: [String] = [], counts: [String] = []
        let folder = ProcessInfo.processInfo.environment["EDEN_SHOTS"].flatMap { $0.isEmpty ? nil : $0 }
        for dark in [false, true] {
            for screen in Self.auditScreens {
                let name = (dark ? "dark " : "") + screen.name
                let file = "audit-" + name.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: " ", with: "-")
                launch(screen.open, screen.extra + (dark ? ["-EDENCODEDark", "YES"] : []))
                pause(2.5)
                if let folder {
                    shot(file)
                    try? app.debugDescription.write(toFile: folder + "/\(file).tree.txt", atomically: true, encoding: .utf8)
                }
                var here = 0
                do {
                    try app.performAccessibilityAudit { issue in
                        here += 1
                        let element = issue.element.map { "\($0.label) \($0.frame)" } ?? "-"
                        found.append("\(name): \(issue.compactDescription) · \(element)")
                        details.append("\(name): \(issue.compactDescription) · \(element)\n    \(issue.detailedDescription)")
                        return true  // (written down, not failed: this walk only looks)
                    }
                } catch {
                    // (The audit has its own time limit, which a busy Mac can pass on a long screen:
                    // written down as that screen's line, and the walk goes on.)
                    found.append("\(name): the audit didn't finish: \(error.localizedDescription)")
                }
                counts.append("\(name): \(here)")
                app.terminate()
            }
        }
        let text = (["\(found.count) findings"] + counts + [""] + found).joined(separator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = "accessibility-audit"
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder {
            try? text.write(toFile: folder + "/accessibility-audit.txt", atomically: true, encoding: .utf8)
            try? details.joined(separator: "\n").write(toFile: folder + "/accessibility-audit-details.txt", atomically: true, encoding: .utf8)
        }
        print("AUDIT:\n" + text)
    }
}
