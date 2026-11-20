import XCTest

/// The iPhone's session read as a chat (redesign item 3 A, the mockups 03-session-a, a-2 and
/// a-3) on the demo's "Resume after restart" (session:11): each turn's work folded into one
/// line, which opens into its steps; the files chip opens Changes; the receipt is one quiet line;
/// while a turn runs its line is live.
final class SessionChatUITests: EdenUITestCase {
    private var firstWork: XCUIElement { app.buttons["Worked 9 minutes, 12 steps"] }

    /// 03-session-a: two turns, four short pieces each, on one screen.
    func testEachTurnReadsAsItsWordsAWorkLineTheReplyAndItsReceipt() throws {
        try phoneLayout()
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
        try phoneLayout()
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
        try phoneLayout()
        launch("session:11")
        let chip = app.buttons["4 files changed, 42 lines added, 7 removed. See the changes"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        chip.tap()
        XCTAssertTrue(app.staticTexts["Changes"].waitForExistence(timeout: 5), "the chip didn't open Changes")
    }

    /// 03-session-a-3: while the second turn runs, its line is live: the time so far and the
    /// step it's on. The input bar steers.
    func testWhileATurnRunsItsLineIsLive() throws {
        try phoneLayout()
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
        try phoneLayout()
        launch("session:11", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["Worked 1 minute, 3 steps"].waitForExistence(timeout: 10))
        pause(1)
        shot("03-session-a-big-1")
        var clipped = try chatClipped()
        // (At AX5, past the old AX3 stop, the session is longer and the title pill taller: the
        // swipes go on the transcript, between the pill and the input bar, as many as it takes.)
        let pill = app.buttons["session-title"].frame, bar = app.buttons["model-label"].frame
        let middle = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: (pill.maxY + bar.minY) / 2))
        let reach = max(60, (bar.minY - pill.maxY) / 2 - 10)
        for _ in 0..<12 where !firstWork.exists {
            middle.withOffset(CGVector(dx: 0, dy: -reach / 2)).press(forDuration: 0.02, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: reach)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertTrue(firstWork.waitForExistence(timeout: 5))
        pause(1)
        shot("03-session-a-big-2")
        clipped += try chatClipped()
        XCTAssertEqual(clipped, [])
    }

    /// The audit's cut words between the header and the input bar.
    // MARK: - The iPhone's terminal (2026-11-15)

    /// The session title's menu has Terminal; it opens full screen, locked until Face ID, and
    /// Done goes back to the session.
    func testTheTitleMenuOpensTheTerminalLockedUntilFaceID() throws {
        // (The title's menu has Terminal only outside the iPad's split, which has its own pane.)
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPad's terminal is its pane") }
        launch("session:11", ["-EDENCODEDeviceLock", "ask"])  // (a phone with a passcode)
        let title = app.buttons["session-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "no session title")
        title.tap()
        let terminal = app.buttons["Terminal"]
        XCTAssertTrue(terminal.waitForExistence(timeout: 5), "no Terminal in the title's menu")
        terminal.tap()
        XCTAssertTrue(element("The terminal runs commands on your Mac.").waitForExistence(timeout: 5), "the terminal didn't open locked")
        XCTAssertTrue(app.buttons["Unlock with Face ID"].exists)
        shot("terminal-locked")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.textFields["Message Eden Code"].waitForExistence(timeout: 5), "Done didn't go back to the session")
        // (The cover may still be animating away.)
        XCTAssertTrue(app.buttons["Unlock with Face ID"].waitForNonExistence(timeout: 5), "the terminal stayed up after Done")
    }

    /// On a phone with no passcode the terminal fails closed (Exterminator 57142e6a, R2-62): it
    /// stays locked, says why, and offers no unlock that can't happen.
    func testOnAPhoneWithNoPasscodeTheTerminalStaysLockedAndSaysWhy() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPad's terminal is its pane") }
        launch("terminal-locked:11", ["-EDENCODEDeviceLock", "noPasscode"])
        XCTAssertTrue(element("The terminal runs commands on your Mac.").waitForExistence(timeout: 10), "the terminal didn't open locked")
        let why = app.staticTexts["terminal-no-passcode"]
        XCTAssertTrue(why.waitForExistence(timeout: 5), "the locked terminal didn't say it needs a passcode")
        XCTAssertTrue(why.label.contains("has no passcode"), why.label)
        XCTAssertFalse(app.buttons["Unlock with Face ID"].exists, "an unlock was offered with nothing to check the owner")
        XCTAssertFalse(app.textFields["Type a command"].exists, "the terminal opened")
        shot("terminal-no-passcode")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.textFields["Message Eden Code"].waitForExistence(timeout: 5), "Done didn't go back to the session")
    }

    /// Unlocked: a command typed at the prompt goes to the Mac's shell and its answer shows;
    /// Ctrl-C and the other keys are there; Done hides it and opening it again carries on.
    func testACommandTypedInThePhonesTerminalRunsAndDoneGoesBack() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPad's terminal is its pane") }
        launch("terminal:11")
        let prompt = app.textFields["Type a command"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "the terminal didn't open")
        XCTAssertTrue(element("demo@mac shop %").waitForExistence(timeout: 5), "no prompt from the Mac")
        XCTAssertTrue(app.buttons["Control C"].exists && app.buttons["Tab"].exists, "no terminal keys")
        prompt.tap()
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 1) { tip.tap() }
        prompt.typeText("git status\n")
        XCTAssertTrue(element("(demo: nothing runs)").waitForExistence(timeout: 5), "the command's answer didn't show")
        XCTAssertTrue(element("git status").exists)
        shot("terminal-iphone")
        // The shell is the phone's width: the prompt and the Done are both on screen.
        let done = app.buttons["Done"]
        XCTAssertTrue(done.isHittable)
        // The lines start at the left edge, not centred (as they were in the first screenshot).
        XCTAssertLessThan(element("(demo: nothing runs)").frame.minX, 40, "the terminal's lines aren't at the left")
        done.tap()
        let title = app.buttons["session-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "Done didn't go back to the session")
        title.tap()
        app.buttons["Terminal"].tap()
        XCTAssertTrue(element("(demo: nothing runs)").waitForExistence(timeout: 5), "opening it again lost what it said")
    }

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
