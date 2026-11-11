import XCTest

/// The drawer's search as a hand uses it, on the demo's sample data: the words typed, the
/// Mac's answer grouped as ⌘K groups it, a session opened from it; a file keeping the search to
/// its project.
final class SearchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-EDENCODEFixtures", "YES", "-EDENCODEOpen", "drawer"]
        app.launch()
        return app
    }

    private func labelled(_ app: XCUIApplication, startingWith words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    func testASearchFindsTheSessionAndItsMessagesAndOpensIt() throws {
        let app = launch()
        let field = app.textFields["Search sessions, chats and code"]
        XCTAssertTrue(field.waitForExistence(timeout: 20), "no search field in the drawer")
        field.tap()
        field.typeText("share")
        XCTAssertTrue(app.staticTexts["Chats"].waitForExistence(timeout: 10), "no Chats group")
        XCTAssertTrue(app.staticTexts["Sessions"].exists)
        shot(app, "search-share")
        let session = labelled(app, startingWith: "Session: Fix share-sheet crash")
        XCTAssertTrue(session.exists, "no session row")
        XCTAssertTrue(labelled(app, startingWith: "Chat in Fix share-sheet crash").exists, "no chat row")
        session.tap()
        // The session fills the screen: its title pill says so, and the drawer has gone.
        XCTAssertTrue(labelled(app, startingWith: "Fix share-sheet crash. ").waitForExistence(timeout: 10), "the session didn't open")
        XCTAssertFalse(field.isHittable)
    }

    func testAFileKeepsTheSearchToItsProject() throws {
        let app = launch()
        let field = app.textFields["Search sessions, chats and code"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("cart")
        XCTAssertTrue(app.staticTexts["Files"].waitForExistence(timeout: 10), "no Files group")
        XCTAssertTrue(app.staticTexts["Code"].exists)
        XCTAssertTrue(app.staticTexts["Symbols"].exists)
        XCTAssertTrue(labelled(app, startingWith: "Code in src/checkout/cart.ts, line 1").exists, "no code row")
        XCTAssertTrue(labelled(app, startingWith: "Function cartTotal in src/checkout/cart.ts").exists, "no symbol row")
        shot(app, "search-cart")
        labelled(app, startingWith: "File src/checkout/cart.ts").tap()
        let chip = app.buttons["Only askeden"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "no project chip")
        XCTAssertTrue(labelled(app, startingWith: "Session: Fix share-sheet crash").exists, "askeden's sessions aren't listed")
        XCTAssertFalse(labelled(app, startingWith: "Session: Chat list redesign").exists, "another project's session is listed")
        shot(app, "search-project")
        chip.tap()
        XCTAssertFalse(chip.waitForExistence(timeout: 2))
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let picture = app.screenshot()
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["EDEN_SHOTS"], !folder.isEmpty {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? picture.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
