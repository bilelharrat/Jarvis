import XCTest

/// A swipe is a swipe, not also a tap on what it started on (2026-11-11 hunt: swiping the
/// drawer shut from a row opened that row's session).
final class SwipeUITests: EdenUITestCase {
    /// The drawer shows (its Inbox shortcut: "New session" is also the header's ✎).
    private var drawer: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Inbox")).firstMatch
    }

    /// The title pill's VoiceOver label starts with the open session's name.
    private func titlePill(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ".")).firstMatch
    }

    func testSwipingTheDrawerShutFromARowOpensNoSession() throws {
        launch("drawer:5")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chat list redesign")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the drawer didn't open")
        XCTAssertTrue(drawer.exists)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5)))
        wait("the drawer to shut") { !self.drawer.exists }
        pause(0.8)
        shot("swipe-1-drawer-shut-from-a-row")
        XCTAssertTrue(titlePill("Fix share-sheet crash").exists, "the session open before the swipe stays open")
        XCTAssertFalse(titlePill("Chat list redesign").exists, "the row the swipe started on was opened")
    }

    func testATapOnARowStillOpensIt() throws {
        launch("drawer:5")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chat list redesign")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(titlePill("Chat list redesign").waitForExistence(timeout: 5))
    }

    func testSwipingRightFromAButtonOnlyOpensTheDrawer() throws {
        launch("session:6")
        // (Allow on its card: a swipe that starts there must never answer it.)
        let allow = app.buttons["Allow, with Face ID"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        let level = allow.frame.midY / app.frame.height
        allow.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: level)))
        XCTAssertTrue(drawer.waitForExistence(timeout: 5), "the drawer opened")
        pause(1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.3)).tap()  // (the dimmed screen: shut)
        wait("the drawer to shut") { !self.drawer.exists }
        pause(0.8)
        shot("swipe-2-from-allow")
        XCTAssertTrue(element("Can I add the passkeys table?").exists, "the card the swipe crossed was answered")
    }
}
