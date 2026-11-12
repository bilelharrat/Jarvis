import XCTest

/// The iPhone's session read as a chat (redesign item 3 A, the mockups 03-session-a, a-2 and
/// a-3) on the demo's "Resume after restart" (session:11): each turn's work folded into one
/// line, which opens into its steps; the files chip opens Changes; the receipt is one quiet line;
/// while a turn runs its line is live.
final class SessionChatUITests: EdenUITestCase {
    private var firstWork: XCUIElement { app.buttons["Worked 9 minutes, 12 steps"] }

    /// 03-session-a: two turns, four short pieces each, on one screen.
    func testEachTurnReadsAsItsWordsAWorkLineTheReplyAndItsReceipt() throws {
        launch("session:11")
        XCTAssertTrue(firstWork.waitForExistence(timeout: 10), "no work line for the first turn")
        XCTAssertTrue(app.buttons["Worked 1 minute, 3 steps"].exists)
        let chip = app.buttons["4 files changed, 42 lines added, 7 removed. See the changes"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "no files chip (with the turn's counts)")
        XCTAssertTrue(element("Receipt: 43 tests passed, $1.19").exists)
        XCTAssertTrue(element("Receipt: Restart test passed, $0.13").exists)
        XCTAssertTrue(element("Back after the restart").exists)
        XCTAssertFalse(element("Done: Read TODO.md").exists, "the steps show folded")
        XCTAssertFalse(element("Proof ·").exists, "the receipt's entry shows as its line, not a note")
        // It fits on one screen: the last receipt is above the input bar.
        let last = element("Receipt: Restart test passed")
        let field = app.textFields["Message Eden Code"]
        XCTAssertLessThan(last.frame.maxY, field.frame.minY, "the session doesn't fit above the input bar")
        // The work line and the chip are 44 pt targets (to a pixel: frames come in 1/3 pt).
        XCTAssertGreaterThanOrEqual(firstWork.frame.height, 44 - 0.34)
        XCTAssertGreaterThanOrEqual(chip.frame.height, 44 - 0.34)
        shot("03-session-a")
    }

    /// 03-session-a-2: a tap opens the turn's steps (an icon, the words, a check), the failed
    /// run with its ✗; another shuts them.
    func testTheWorkLineOpensIntoItsStepsAndShutsAgain() throws {
        launch("session:11")
        XCTAssertTrue(firstWork.waitForExistence(timeout: 10))
        firstWork.tap()
        XCTAssertTrue(element("Done: Read TODO.md").waitForExistence(timeout: 3), "the steps didn't open")
        XCTAssertTrue(element("Failed: Ran the tests: 2 failed").exists)
        XCTAssertTrue(element("Done: Ticked 4 items in TODO.md").exists)
        // The line stayed where it was tapped (the steps open below it).
        XCTAssertGreaterThan(firstWork.frame.minY, 80, "the line went up under the header")
        pause(0.6)
        shot("03-session-a-2")
        firstWork.tap()
        wait("the steps to fold again") { !self.element("Done: Read TODO.md").exists }
    }

    func testTheFilesChipOpensTheChanges() throws {
        launch("session:11")
        let chip = app.buttons["4 files changed, 42 lines added, 7 removed. See the changes"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        chip.tap()
        XCTAssertTrue(app.staticTexts["Changes"].waitForExistence(timeout: 5), "the chip didn't open Changes")
    }

    /// 03-session-a-3: while the second turn runs, its line is live: the time so far and the
    /// step it's on. The input bar steers.
    func testWhileATurnRunsItsLineIsLive() throws {
        launch("session:11", ["-EDENCODELiveTurn", "YES"])
        let live = element("Working 1 minute: Restarting Eden Code")
        XCTAssertTrue(live.waitForExistence(timeout: 10), "no live line")
        XCTAssertTrue(firstWork.exists, "the turn before stays folded")
        XCTAssertFalse(element("Back after the restart").exists)
        pause(0.5)
        shot("03-session-a-3")
        live.tap()
        XCTAssertTrue(element("Running: Restarting Eden Code").waitForExistence(timeout: 3), "the step under way isn't in the steps")
    }

    /// A reply streaming in (its bubble wears StreamGlass while it grows) reads as the replies
    /// done above it (Liquid Glass): the same white, rims and shadow, in the same place.
    func testAReplyStreamingInLooksLikeTheRepliesDone() throws {
        launch("session:99", ["-EDENCODEStream", "YES"])
        XCTAssertTrue(element("word12").waitForExistence(timeout: 15), "no streamed words")
        XCTAssertTrue(element("Reply 440").exists, "the reply done above it")
        pause(1.5)
        shot("03-session-streaming")
    }

    /// At the largest text size, the chat's lines wrap rather than cut a word: the newest turn
    /// (where it opens), then the first. (The header's title pill and the input bar are other
    /// screens' parts: BUILD-11-NOTES lists the pill as still cut at this size.)
    func testNoWordsCutShortAtTheLargestTextSize() throws {
        launch("session:11", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["Worked 1 minute, 3 steps"].waitForExistence(timeout: 10))
        pause(1)
        shot("03-session-a-big-1")
        var clipped = try chatClipped()
        app.swipeDown(velocity: .fast)
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(firstWork.waitForExistence(timeout: 5))
        pause(1)
        shot("03-session-a-big-2")
        clipped += try chatClipped()
        XCTAssertEqual(clipped, [])
    }

    /// The audit's cut words between the header and the input bar.
    private func chatClipped() throws -> [String] {
        let top = app.frame.minY + 130, bottom = app.frame.maxY - 150
        var found: [String] = []
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            guard let element = issue.element else { return true }
            let frame = element.frame
            if frame.minY > top && frame.maxY < bottom {
                found.append("\(issue.compactDescription): \(element.label) \(frame)")
            }
            return true
        }
        return found
    }
}
