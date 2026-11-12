import XCTest

/// Apple's accessibility audit on the screens that had findings in the 2026-11-11 hunt: 44 pt
/// targets (Changes' back and Read aloud, the card's links, "2 files changed") and words cut
/// short at the largest text sizes (the card's and the Changes screen's two buttons, the title).
final class AccessibilityUITests: EdenUITestCase {
    private let biggest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    /// The audit's findings of these kinds on the screen now, in words.
    private func findings(_ kinds: XCUIAccessibilityAuditType) throws -> [String] {
        var found: [String] = []
        try app.performAccessibilityAudit(for: kinds) { issue in
            let element = issue.element
            found.append("\(issue.compactDescription): \(element?.label ?? "?") \(element.map { "\($0.frame)" } ?? "")")
            return true
        }
        return found
    }

    func testTargetsAreBigEnough() throws {
        for screen in ["changes:5", "session:6", "session:5"] {
            launch(screen)
            pause(2.5)
            // (A diff's lines are its code's lines, 18 pt each, as in any code view; a tap on one
            // comments on it, and each change has its own 40 pt comment button too.)
            // (The iPhone's input box, 5 A, gives Dictate its 44 pt too.)
            let found = try findings(.hitRegion).filter {
                !$0.contains(": Added ") && !$0.contains(": Removed ") && !$0.contains(": Line ")
            }
            XCTAssertEqual(found, [], "\(screen): \(found.joined(separator: "; "))")
            app.terminate()
        }
    }

    /// At the largest text size the two-button rows grow for their words, and Changes' title
    /// stays one word (the audit doesn't see a word cut to "Not n…", so this measures: the rows
    /// were a fixed 50 pt, the title broke into "Chan / ges").
    func testNoWordsCutShortAtTheLargestTextSizes() throws {
        launch("session:6", biggest)
        // (The iPhone's small card, 4 A: Deny and Allow grow with their words too.)
        let no = app.buttons["Deny"], yes = app.buttons["Allow, with Face ID"]
        XCTAssertTrue(no.waitForExistence(timeout: 10))
        pause(1.5)
        shot("big-session-6")
        XCTAssertGreaterThanOrEqual(no.frame.height, 46, "Deny was cut to fit")
        XCTAssertEqual(no.frame.height, yes.frame.height, accuracy: 1, "Deny and Allow aren't one height")
        XCTAssertEqual(try findings(.textClipped), [])
        app.terminate()

        launch("changes:5", biggest)
        let open = app.buttons["Open pull request"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        pause(1.5)
        shot("big-changes-5")
        XCTAssertGreaterThan(open.frame.height, 60, "Open pull request was cut to fit 50 pt")
        let title = app.staticTexts["Changes"]
        XCTAssertLessThan(title.frame.height, 90, "the title broke inside the word")
        XCTAssertEqual(try findings(.textClipped), [])
    }
}
