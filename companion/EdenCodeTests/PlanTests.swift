import XCTest
@testable import EdenCode

/// The session's plan, folding (build 14): its heading's words, what VoiceOver reads, the step
/// under way, and when it starts folded; the owner's choice kept per session.
@MainActor
final class PlanTests: XCTestCase {
    private func plan(_ steps: [(String, Bool)]) -> [PhoneView.Todo] {
        steps.map { PhoneView.Todo(text: $0.0, done: $0.1) }
    }

    func testTheHeadingSaysHowManyStepsAreDone() {
        XCTAssertEqual(PlanCard.progress(plan([("Read", false), ("Fix", false), ("Test", false)])), "0 of 3 done")
        XCTAssertEqual(PlanCard.progress(plan([("Read", true), ("Fix", true), ("Test", false)])), "2 of 3 done")
        XCTAssertEqual(PlanCard.progress(plan([("Read", true)])), "1 of 1 done")
    }

    func testTheStepUnderWayIsTheFirstNotDone() {
        // (A step done out of order doesn't move it on.)
        let steps = plan([("Read", true), ("Fix", false), ("Test", true), ("Ship", false)])
        XCTAssertEqual(PlanCard.current(steps)?.text, "Fix")
        XCTAssertNil(PlanCard.current(plan([("Read", true), ("Fix", true)])), "every step done: none under way")
    }

    func testVoiceOverReadsOneButtonWithTheStepUnderWay() {
        let steps = plan([("Read", true), ("Label the Usage sheet", false), ("Test", false), ("Ship", false)])
        XCTAssertEqual(PlanCard.spoken(steps, folded: true), "Plan, 1 of 4 done, collapsed. Current step: Label the Usage sheet")
        XCTAssertEqual(PlanCard.spoken(steps, folded: false), "Plan, 1 of 4 done, expanded. Current step: Label the Usage sheet")
        XCTAssertEqual(PlanCard.spoken(plan([("Read", true), ("Ship", true)]), folded: true), "Plan, 2 of 2 done, collapsed")
    }

    func testAPlanOfMoreThanThreeStepsStartsFolded() {
        XCTAssertFalse(PlanFolds.foldedByDefault(1))
        XCTAssertFalse(PlanFolds.foldedByDefault(3))
        XCTAssertTrue(PlanFolds.foldedByDefault(4))
        XCTAssertTrue(PlanFolds.foldedByDefault(56), "the owner's 56-step plan")
        let folds = PlanFolds()
        let five = PlanFolds.name(mac: "studio", session: 5)
        XCTAssertFalse(folds.isFolded(five, count: 3))
        XCTAssertTrue(folds.isFolded(five, count: 4), "unchosen, it follows the plan's length")
    }

    func testTheOwnersChoiceIsKeptPerSession() {
        let folds = PlanFolds()
        let five = PlanFolds.name(mac: "studio", session: 5)
        let six = PlanFolds.name(mac: "studio", session: 6)
        let otherFive = PlanFolds.name(mac: "air", session: 5)
        folds.choose(five, folded: false)
        XCTAssertFalse(folds.isFolded(five, count: 56), "opened, it stays open however long")
        XCTAssertTrue(folds.isFolded(six, count: 56), "another session keeps its own")
        XCTAssertTrue(folds.isFolded(otherFive, count: 56), "another Mac's session 5 is another session")
        folds.choose(six, folded: true)
        XCTAssertTrue(folds.isFolded(six, count: 2), "folded by the owner, a short plan stays folded")
        folds.choose(five, folded: true)
        XCTAssertTrue(folds.isFolded(five, count: 56))
    }

    func testTheDemoHasALongPlanThatStartsFolded() {
        let steps = DemoBackend().view(7).todos
        XCTAssertEqual(steps.count, 18)
        XCTAssertTrue(PlanFolds.foldedByDefault(steps.count))
        XCTAssertEqual(PlanCard.progress(steps), "5 of 18 done")
        XCTAssertEqual(PlanCard.current(steps)?.text, "Label the Notifications section")
        XCTAssertEqual(DemoBackend().view(5).todos, [], "the other sessions have no plan")
    }
}
