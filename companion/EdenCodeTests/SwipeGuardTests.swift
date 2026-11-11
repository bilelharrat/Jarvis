import XCTest
@testable import EdenCode

/// A sideways swipe (the drawer's) is never also a tap on the button it started on: swiping
/// the drawer shut from a row opened that row's session too (2026-11-11).
@MainActor
final class SwipeGuardTests: XCTestCase {
    override func setUp() {
        super.setUp()
        SwipeGuard.reset()
    }

    override func tearDown() {
        SwipeGuard.reset()
        super.tearDown()
    }

    func testOnlyAMostlySidewaysMoveIsASwipe() {
        XCTAssertTrue(SwipeGuard.isSideways(CGSize(width: -60, height: 10)))
        XCTAssertTrue(SwipeGuard.isSideways(CGSize(width: 30, height: -14)))
        XCTAssertFalse(SwipeGuard.isSideways(CGSize(width: 20, height: 30)))  // a scroll
        XCTAssertFalse(SwipeGuard.isSideways(CGSize(width: 0, height: 0)))
    }

    func testATapDuringOrJustAfterASwipeIsNoTap() {
        let now = Date()
        XCTAssertTrue(SwipeGuard.allowsTap(now: now))
        SwipeGuard.moved()
        XCTAssertFalse(SwipeGuard.allowsTap(now: now), "the button's touch-up before the swipe's end")
        SwipeGuard.ended(now: now)
        XCTAssertFalse(SwipeGuard.allowsTap(now: now.addingTimeInterval(0.05)), "the touch-up just after it")
        XCTAssertTrue(SwipeGuard.allowsTap(now: now.addingTimeInterval(SwipeGuard.settle + 0.05)), "a real tap later")
    }

    func testATouchThatNeverWentSidewaysBlocksNothing() {
        let now = Date()
        SwipeGuard.ended(now: now)  // (a scroll, or a tap: the drawer's gesture ends for those too)
        XCTAssertTrue(SwipeGuard.allowsTap(now: now))
    }
}
