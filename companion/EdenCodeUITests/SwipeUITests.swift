import XCTest

/// A swipe is a swipe, not also a tap on what it started on (2026-11-11 hunt: swiping the
/// drawer shut from a row opened that row's session). The drawer went with the redesign's 1 A
/// (the list of sessions is home): a row swiped left shows its actions and opens nothing, a
/// tap still opens it, and a sideways swipe across Allow answers nothing.
final class SwipeUITests: EdenUITestCase {
    /// A row on the list: its VoiceOver words start with the session's name.
    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
    }

    /// The title pill's VoiceOver label starts with the open session's name.
    private func titlePill(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ".")).firstMatch
    }

    func testSwipingARowLeftOpensNoSession() throws {
        try phoneLayout()
        launch()
        let chat = row("Chat list redesign")
        XCTAssertTrue(chat.waitForExistence(timeout: 10), "no list")
        chat.swipeLeft()
        XCTAssertTrue(app.buttons["Archive"].waitForExistence(timeout: 5))
        pause(0.8)
        shot("swipe-1-row-left")
        XCTAssertFalse(titlePill("Chat list redesign").exists, "the row the swipe started on was opened")
    }

    func testATapOnASearchResultStillOpensIt() throws {
        launch("search", ["-EDENCODESearch", "share"])
        let found = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Session: Fix share-sheet crash")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10), "the search found nothing")
        found.tap()
        XCTAssertTrue(titlePill("Fix share-sheet crash").waitForExistence(timeout: 5), "a tap on the result didn't open it")
    }

    func testATapOnARowStillOpensIt() throws {
        launch()
        let chat = row("Chat list redesign")
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        chat.tap()
        XCTAssertTrue(titlePill("Chat list redesign").waitForExistence(timeout: 5))
    }

    func testSwipingAcrossAllowAnswersNothing() throws {
        try phoneLayout()
        launch("session:6")
        // (Allow on its card: a swipe that starts there must never answer it.)
        let allow = app.buttons["Allow, with Face ID"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        let level = allow.frame.midY / app.frame.height
        allow.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: level)))
        pause(1)
        shot("swipe-2-from-allow")
        XCTAssertTrue(element("Run a database migration").exists, "the card the swipe crossed was answered")
        XCTAssertTrue(titlePill("Passkey sign-in").exists, "the swipe left the session")
    }
}
