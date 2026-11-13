import XCTest

/// The session's plan folds (build 14) on the demo's "VoiceOver labels" (session:7), 5 of its
/// 18 steps done: it opens folded, its heading one button that reads the count and the step
/// under way; a tap opens every step and another folds it again; the owner's choice holds when
/// the session is opened again; at the largest text size no word is cut.
final class PlanUITests: EdenUITestCase {
    private var plan: XCUIElement { app.buttons["plan"] }
    /// A step after the one under way: it shows only when the plan is open.
    private var laterStep: XCUIElement { element("Write up what changed") }
    private let folded = "Plan, 5 of 18 done, collapsed. Current step: Label the Notifications section"
    private let open = "Plan, 5 of 18 done, expanded. Current step: Label the Notifications section"

    func testALongPlanStartsFoldedOpensOnATapAndFoldsAgain() throws {
        launch("session:7")
        XCTAssertTrue(plan.waitForExistence(timeout: 15), "no plan")
        XCTAssertEqual(plan.label, folded)
        XCTAssertTrue(element("Label the Notifications section").exists, "folded, the step under way shows")
        XCTAssertFalse(laterStep.exists, "folded, the other steps don't")
        XCTAssertGreaterThanOrEqual(plan.frame.height, 44, "the heading is a 44 pt target")
        pause(0.5)
        shot("plan-1-folded")

        let top = plan.frame.minY
        plan.tap()
        wait("the plan to open") { self.plan.label == self.open }
        XCTAssertTrue(laterStep.waitForExistence(timeout: 3), "open, every step shows")
        let done = element("List the buttons with no label")
        XCTAssertTrue(done.exists, "the steps done too")
        XCTAssertEqual(plan.frame.minY, top, accuracy: 2, "the heading stays under the finger")
        XCTAssertGreaterThanOrEqual(plan.frame.height, 44)
        // (Its frame is the heading's: wrapped in the card's glass it took in every step, and a
        // tap on its middle landed on a step.)
        XCTAssertLessThanOrEqual(plan.frame.maxY, done.frame.minY + 1, "the heading's frame took in the steps")
        pause(0.6)
        shot("plan-2-open")

        plan.tap()
        wait("the plan to fold again") { self.plan.label == self.folded && !self.laterStep.exists }
    }

    /// Opened, it stays open when the owner goes back to the list and opens the session again.
    func testTheOwnersChoiceHoldsWhenTheSessionOpensAgain() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPad keeps the list beside the session") }
        launch("session:7")
        XCTAssertTrue(plan.waitForExistence(timeout: 15), "no plan")
        plan.tap()
        wait("the plan to open") { self.plan.label == self.open }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sessions")).firstMatch.tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "VoiceOver labels,")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "not back on the list")
        row.tap()
        XCTAssertTrue(plan.waitForExistence(timeout: 10), "the session didn't open again")
        XCTAssertEqual(plan.label, open, "the plan didn't stay open")
        XCTAssertTrue(laterStep.exists)
    }

    /// At the largest text size (AX3, the app's cap) the heading and the steps wrap: none is cut,
    /// folded or open.
    func testNoWordsCutAtTheLargestTextSize() throws {
        launch("session:7", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(plan.waitForExistence(timeout: 15), "no plan")
        XCTAssertEqual(plan.label, folded)
        pause(1)
        shot("plan-3-folded-largest")
        var clipped = try planClipped(from: plan.frame.minY - 1)
        plan.tap()
        wait("the plan to open") { self.plan.label == self.open }
        app.swipeUp()
        pause(1)
        shot("plan-4-open-largest")
        clipped += try planClipped(from: app.frame.minY + 130)
        XCTAssertEqual(clipped, [])
    }

    /// The audit's cut words in the plan: below `top`, above the bar at the bottom (the jobs'
    /// line, then the input box). (At the largest text sizes the session's two jobs fold into
    /// one line, build 15: BackgroundJobsUITests holds that line to its own words.)
    private func planClipped(from top: CGFloat) throws -> [String] {
        let onTheLine = app.buttons["Stop: VoiceOver audit"], folded = app.buttons["2 running in the background"]
        let jobs = folded.exists ? folded : onTheLine
        let bottom = jobs.exists ? jobs.frame.minY : app.frame.maxY - 150
        var found: [String] = []
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            guard let element = issue.element else { return true }
            let frame = element.frame
            if frame.minY >= top && frame.maxY <= bottom {
                found.append("\(issue.compactDescription): \(element.label) \(frame)")
            }
            return true
        }
        return found
    }
}
