import XCTest

/// The Changes screen (demo: "Fix share-sheet crash" changed two files): back to the session
/// with the edge swipe every pushed iPhone screen has, and Keep on a change.
final class ChangesUITests: EdenUITestCase {
    private var header: XCUIElement { app.staticTexts["Changes"] }

    func testAnEdgeSwipeGoesBackToTheSession() throws {
        launch("changes:5")
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.55))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.55)))
        wait("the session to come back") { !self.header.exists }
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 5), "not back on the session")
        shot("changes-2-swiped-back")
    }

    func testKeepMarksTheChangeKept() throws {
        launch("changes:5")
        let keep = app.buttons["Keep"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 10))
        shot("changes-1-open")
        keep.tap()
        wait("the change to be kept") { self.app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Kept'")).count == 2 }
        XCTAssertFalse(app.buttons["Keep"].exists, "both changes are kept now")
    }
}
