import XCTest

/// Opening a session over a slow connection says so (it was an empty screen until the first
/// answer came).
final class OpeningUITests: EdenUITestCase {
    func testASessionOnItsWaySaysSo() throws {
        launch("session:11", ["-EDENCODEPageDelay", "2500"])
        XCTAssertTrue(element("Opening the session").waitForExistence(timeout: 2), "an empty screen while it opens")
        shot("open-1-on-its-way")
        XCTAssertTrue(element("Back after the restart").waitForExistence(timeout: 10))
        XCTAssertFalse(element("Opening the session").exists)
        shot("open-2-opened")
    }
}
