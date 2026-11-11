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
            let found = try findings(.hitRegion)
            XCTAssertEqual(found, [], "\(screen): \(found.joined(separator: "; "))")
            app.terminate()
        }
    }

    func testNoWordsCutShortAtTheLargestTextSizes() throws {
        for screen in ["session:6", "changes:5"] {
            launch(screen, biggest)
            pause(2.5)
            shot("big-\(screen.replacingOccurrences(of: ":", with: "-"))")
            let found = try findings(.textClipped)
            XCTAssertEqual(found, [], "\(screen): \(found.joined(separator: "; "))")
            app.terminate()
        }
    }
}
