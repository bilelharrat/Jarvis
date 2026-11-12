import XCTest

/// The App Store's screenshots (Eden Code/docs/app-store/screenshots/), named by screen: the
/// demo's sample sessions as a paired Mac shows them, without the demo's strip
/// (-EDENCODEStoreShots, Debug builds only). Taken only when EDEN_STORE_SHOTS names a folder:
///
///     TEST_RUNNER_EDEN_STORE_SHOTS=<folder> xcodebuild test-without-building … \
///         -only-testing:EdenCodeUITests/AppStoreShotsUITests
///
/// on the largest iPhone and the largest iPad, each at its own size, with the status bar set
/// (xcrun simctl status_bar … override --time 9:41 …). The iPad is turned to landscape: its
/// layout is the sidebar beside the session.
final class AppStoreShotsUITests: EdenUITestCase {
    private struct Screen {
        let name: String
        let open: String?
        var extra: [String] = []
        let shows: (XCUIApplication) -> XCUIElement
        var then: ((XCUIApplication) -> Void)?
    }

    private static func starting(_ words: String) -> (XCUIApplication) -> XCUIElement {
        { app in app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch }
    }

    private static func containing(_ words: String) -> (XCUIApplication) -> XCUIElement {
        { app in app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch }
    }

    private static let iPhone: [Screen] = [
        Screen(name: "01-sessions", open: nil, shows: starting("Passkey sign-in,")),
        Screen(name: "02-session", open: "session:5", shows: containing("Running tests")),
        Screen(name: "03-approval", open: "session:6", shows: containing("Run a database migration")),
        Screen(name: "04-changes", open: "changes:5", shows: { $0.staticTexts["Changes"] }),
        Screen(name: "05-file", open: "changes:5", shows: { $0.buttons["Back to the files"] }, then: { app in
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'share.js in '")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 15), "no share.js on Changes")
            row.tap()
        }),
        Screen(name: "06-search", open: "search", extra: ["-EDENCODESearch", "passkey"],
               shows: starting("File worker/src/auth/passkey.ts")),
        Screen(name: "07-usage", open: "usage", shows: { $0.staticTexts["usage.today"] }),
    ]

    private static let iPad: [Screen] = [
        Screen(name: "01-session", open: "session:5", shows: containing("Running tests")),
        Screen(name: "02-approval", open: "session:6", shows: containing("Run a database migration")),
        Screen(name: "03-changes", open: "changes:5", shows: containing("share.js")),
    ]

    func testAppStoreScreenshots() throws {
        guard let folder = ProcessInfo.processInfo.environment["EDEN_STORE_SHOTS"], !folder.isEmpty else {
            throw XCTSkip("Only for the App Store's pictures: set EDEN_STORE_SHOTS to a folder")
        }
        continueAfterFailure = true  // (one screen that doesn't come still leaves the others' pictures)
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        if pad { XCUIDevice.shared.orientation = .landscapeLeft }
        let device = pad ? "ipad" : "iphone"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for screen in pad ? Self.iPad : Self.iPhone {
            launch(screen.open, screen.extra + ["-EDENCODEStoreShots", "YES"])
            screen.then?(app)
            XCTAssertTrue(screen.shows(app).waitForExistence(timeout: 15), "\(screen.name) didn't open")
            XCTAssertFalse(app.buttons["Exit demo"].exists, "the demo's strip is in \(screen.name)")
            pause(2.5)  // (the glass and the lists settle)
            let picture = XCUIScreen.main.screenshot()
            let attachment = XCTAttachment(screenshot: picture)
            attachment.name = "\(device)-\(screen.name)"
            attachment.lifetime = .keepAlways
            add(attachment)
            try picture.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(device)-\(screen.name).png"))
            app.terminate()
        }
    }
}
