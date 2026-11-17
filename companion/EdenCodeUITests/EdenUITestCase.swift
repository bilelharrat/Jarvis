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

    /// For a test of the iPhone's own layout (its list, its Changes screen, its input box):
    /// skipped on the iPad, which lays these out its own way (IPadHome), and has its own tests.
    func phoneLayout() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPhone's layout: the iPad has its own") }
    }

    /// Launches the demo on `open` (session:5, changes:5, home, search, newtask, inbox, queue,
    /// settings, …; nothing: the list of sessions, where the iPhone opens).
    @discardableResult
    func launch(_ open: String? = nil, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // (Settings › Text size at none, the device's own size, unless the test sets it: a step
        // a test left would make every later test draw bigger.)
        let steps = extra.contains("-edencode.textSteps") ? [] : ["-edencode.textSteps", "0"]
        app.launchArguments = ["-EDENCODEFixtures", "YES"] + (open.map { ["-EDENCODEOpen", $0] } ?? []) + steps + extra
        app.launch()
        if cameUpWithoutTheDemo(app) {
            // (Once more: on a fresh install the app can start without its launch arguments.)
            print("EDENUITEST the app came up on its pairing screen, not the demo: launched again")
            app.terminate()
            app.launch()
        }
        self.app = app
        return app
    }

    /// The app opened on its first pairing screen ("Try a demo"), not the demo it was launched
    /// into: on a fresh install it can start without its launch arguments (the dark run of
    /// 2026-11-12: the icon still said "Installing…" as HomeUITests began, and the app came up
    /// on pairing, failing testANewTaskStartsFromTheList). False once the demo's strip shows.
    private func cameUpWithoutTheDemo(_ app: XCUIApplication) -> Bool {
        let demo = app.buttons["Exit demo"], pairing = app.buttons["Try a demo"]
        let end = Date().addingTimeInterval(8)
        while Date() < end {
            if demo.exists { return false }
            if pairing.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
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

    /// The element is there now, or comes within `timeout`. (waitForExistence alone first looks
    /// a second later, even for what's already on screen: eleven of them made a test 11 s longer.)
    func shows(_ element: XCUIElement, within timeout: TimeInterval = 5) -> Bool {
        element.exists || element.waitForExistence(timeout: timeout)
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
