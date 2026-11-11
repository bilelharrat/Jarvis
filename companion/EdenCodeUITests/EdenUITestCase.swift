import XCTest

/// Eden Code on the demo's sample data (DemoBackend, -EDENCODEFixtures YES): no Mac, nothing
/// on the network. Each test launches the app on the screen it needs (-EDENCODEOpen).
///
/// Screenshots: attached to the results, and written as PNGs to the folder in EDEN_SHOTS when
/// it's set (xcodebuild passes TEST_RUNNER_EDEN_SHOTS on as EDEN_SHOTS).
class EdenUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() {
        app?.terminate()
        super.tearDown()
    }

    /// Launches the demo on `open` (session:5, changes:5, home, search, newtask, inbox, queue,
    /// settings, …; nothing: the list of sessions, where the iPhone opens).
    @discardableResult
    func launch(_ open: String? = nil, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-EDENCODEFixtures", "YES"] + (open.map { ["-EDENCODEOpen", $0] } ?? []) + extra
        app.launch()
        self.app = app
        return app
    }

    /// A screenshot, attached and (with EDEN_SHOTS) saved as <folder>/<name>.png.
    func shot(_ name: String) {
        let picture = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["EDEN_SHOTS"], !folder.isEmpty {
            let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? picture.pngRepresentation.write(to: url)
        }
    }

    /// The first element of any kind whose label contains the words.
    func element(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Waits until the condition holds (polling), or fails after `timeout` seconds.
    func wait(_ what: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
              until condition: () -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTFail("Timed out waiting for \(what)", file: file, line: line)
    }

    /// Lets the screen settle (animations, a long poll's answer).
    func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }
}
