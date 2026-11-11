import XCTest

/// The session's background jobs above the input bar, as the Mac window has them: one or two
/// on the line, more folded into "↳ N running in the background ›" that opens a list with a
/// Stop on each (demo: "Fix share-sheet crash" runs four, "VoiceOver labels" two).
final class BackgroundJobsUITests: EdenUITestCase {
    func testMoreThanTwoFoldIntoOneLineThatOpensWithAStopEach() throws {
        launch("session:5")
        let line = app.buttons["4 running in the background"]
        XCTAssertTrue(line.waitForExistence(timeout: 15), "no folded line above the input bar")
        XCTAssertFalse(app.buttons["Stop: tail -f server.log"].exists, "folded, the jobs don't show")
        XCTAssertTrue(app.textFields["Message Eden Code"].exists)
        XCTAssertLessThan(line.frame.maxY, app.textFields["Message Eden Code"].frame.minY, "the line sits above the input bar")
        shot("jobs-1-folded")

        let lineAt = line.frame
        line.tap()
        let newest = app.buttons["Stop: tail -f server.log"]
        XCTAssertTrue(newest.waitForExistence(timeout: 5), "opened, each job has its Stop")
        pause(0.5)
        shot("jobs-2-open")
        // (VoiceOver's frame of the line is the line, not the whole box: a finger on a job
        // found the line's button instead of the job.)
        XCTAssertEqual(line.frame.height, lineAt.height, accuracy: 2, "the line's frame took in the list")
        // A tap on a job's name doesn't fold the list.
        app.staticTexts["Review the share flow"].tap()
        pause(0.6)
        XCTAssertTrue(newest.exists)
        let oldest = app.buttons["Stop: npm test -- --watch"]
        XCTAssertTrue(oldest.exists)
        XCTAssertLessThan(newest.frame.minY, oldest.frame.minY, "newest first")
        XCTAssertEqual(line.frame.minY, lineAt.minY, accuracy: 2, "the line stays under the finger")
        XCTAssertLessThan(oldest.frame.maxY, line.frame.minY + 1, "the list opens above the line")

        newest.tap()
        XCTAssertTrue(app.buttons["3 running in the background"].waitForExistence(timeout: 8), "the stopped job left the line")
        XCTAssertFalse(app.buttons["Stop: tail -f server.log"].exists)
        shot("jobs-3-one-stopped")

        // Folded again, and kept so for this session.
        app.buttons["3 running in the background"].tap()
        pause(0.6)
        XCTAssertFalse(app.buttons["Stop: npm test -- --watch"].exists)
    }

    func testOneOrTwoSitOnTheLineEachWithItsStop() throws {
        launch("session:7")
        let first = app.buttons["Stop: VoiceOver audit"]
        XCTAssertTrue(first.waitForExistence(timeout: 15), "two jobs sit on the line")
        let second = app.buttons["Stop: xcodebuild test"]
        XCTAssertTrue(second.exists)
        XCTAssertEqual(first.frame.midY, second.frame.midY, accuracy: 2, "side by side, one line")
        XCTAssertFalse(app.buttons["2 running in the background"].exists, "two don't fold")
        shot("jobs-4-two-on-the-line")
    }
}
