import XCTest

/// Typing into the input bar as a hand does (2026-11-10, the owner: "the input lags"): 40
/// characters into the demo's long session, timed (the clock, and the app's own CPU time for
/// them), a few times over. Each round prints one "EDENTYPING" line; the averages are in the
/// test log as XCTest's measured lines.
final class ComposerTypingTests: XCTestCase {
    static let forty = "Fix the share sheet crash on iPad please"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testTypingFortyCharactersInALongSession() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-EDENCODEFixtures", "YES", "-EDENCODEOpen", "session:99", "-edencode.textSteps", "0"]
        app.launch()
        let field = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Message Eden Code")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20), "no input bar")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "no keyboard")

        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        options.iterationCount = 5
        var round = 0
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(application: app)], options: options) {
            round += 1
            let start = Date()
            startMeasuring()
            field.typeText(Self.forty)
            stopMeasuring()
            let took = Date().timeIntervalSince(start)
            print(String(format: "EDENTYPING round %d: 40 characters in %.0f ms (%.1f ms a key)", round, took * 1000, took * 1000 / 40))
            XCTAssertEqual((field.value as? String)?.hasSuffix(Self.forty), true, "the text didn't arrive whole")
            // Back to empty for the next round (not timed).
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: Self.forty.count))
        }
        field.typeText(Self.forty)
        shot(app, "composer-typed")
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
