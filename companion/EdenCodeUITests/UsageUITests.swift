import XCTest

/// The iPhone's Usage page and the Mac's line (iPhone redesign 8 A, 2026-11-11), on the demo:
/// today's cost beside Settings on the home (1 A's list) opens Usage (mockup a-1: today by
/// model, the plan's limits with their resets, each session's cost and time); close to a limit
/// the button shows it in orange (a-3); the Mac's line at the home's foot says how the phone
/// reaches it, and while the Mac sleeps a card says what to do in the new-session bar's place
/// (9 B) and the working sessions are paused (a-2). Pictures go to EDEN_SHOTS.
final class UsageUITests: EdenUITestCase {
    private var usageButton: XCUIElement { app.buttons["usage.button"] }

    private func openHome(_ extra: [String] = []) {
        launch("home", extra)
        XCTAssertTrue(usageButton.waitForExistence(timeout: 15), "no Usage button beside Settings")
        pause(1)
    }

    func testTodaysCostBesideSettingsOpensUsage() throws {
        openHome()
        XCTAssertEqual(usageButton.label, "Usage: $4.51 today")
        XCTAssertTrue(app.buttons["Settings"].exists, "Settings left the home's header")
        // (44 pt: the frame comes back as 43.999999999999986 from the point conversion)
        XCTAssertGreaterThanOrEqual(usageButton.frame.height, 44 - 0.001)
        shot("usage-a3-1-button")
        usageButton.tap()
        XCTAssertTrue(app.staticTexts["usage.today"].waitForExistence(timeout: 10), "Usage didn't open")
        pause(1)
        XCTAssertEqual(app.staticTexts["usage.today"].label, "Today, $4.51")
        for words in ["of your $20.00 daily cap", "At API prices. Claude’s share is covered by your plan.", "Claude plan",
                      "Updated a minute ago", "Sessions today"] {
            XCTAssertTrue(app.staticTexts[words].exists, "no “\(words)”")
        }
        for model in ["Opus 5.5, $2.20", "Sonnet 5.5, $1.69", "GPT-6.1 Sol, $0.50", "Haiku 5, $0.12"] {
            XCTAssertTrue(element(model).exists, "no bar for \(model)")
        }
        XCTAssertTrue(element("5-hour limit, 38% used").exists)
        XCTAssertTrue(element("Weekly limit, 61% used").exists)
        XCTAssertTrue(element("Resets in 1 h 39 min").exists, "the 5-hour limit doesn't say when it resets")
        shot("usage-a1-1-top")
        let row = element("Fix share-sheet crash, Opus 5.5 · 38 min so far, $1.42")
        XCTAssertTrue(row.exists, "no row for the session working now")
        XCTAssertTrue(element("Passkey sign-in, Sonnet 5.5 · 18 min, waiting for you, $0.61").exists)
        app.swipeUp()
        pause(0.8)
        shot("usage-a1-2-sessions")
        // A session's row opens it (and Usage goes).
        element("Chat list redesign, Sonnet 5.5 · 9 min").tap()
        wait("the session to open") { !self.app.staticTexts["usage.today"].exists }
        XCTAssertTrue(element("Chat list redesign").waitForExistence(timeout: 5))
    }

    func testCloseToALimitTheButtonShowsTheLimitInOrange() throws {
        openHome(["-EDENCODEUsageNear", "YES"])
        XCTAssertEqual(usageButton.label, "Usage: 86% of the 5-hour limit used")
        shot("usage-a3-2-near-limit")
        usageButton.tap()
        XCTAssertTrue(app.staticTexts["usage.today"].waitForExistence(timeout: 10))
        pause(1)
        XCTAssertTrue(element("5-hour limit, 86% used").exists)
        XCTAssertTrue(element("Resets in 24 min").exists)
        shot("usage-a3-3-limit-in-usage")
    }

    func testTheMacsLineOnTheSameNetworkAndThroughTheRelay() throws {
        openHome(["-EDENCODEMacLink", "direct"])
        let line = app.buttons["mac.line"]
        XCTAssertTrue(line.exists)
        XCTAssertEqual(line.label, "Connected to Demo MacBook Air")
        XCTAssertGreaterThanOrEqual(line.frame.height, 44)
        XCTAssertFalse(app.otherElements["wake.card"].exists)
        shot("usage-a2-1-direct")
        app.terminate()
        // (The demo's own: its sample Mac answers through the relay, as 01-home-a has it.)
        openHome()
        XCTAssertEqual(app.buttons["mac.line"].label, "Connected to Demo MacBook Air through the relay")
        shot("usage-a2-2-relay")
    }

    func testWhileTheMacSleepsTheWakeCardTakesNewSessionsPlace() throws {
        openHome(["-EDENCODEMacLink", "asleep"])
        XCTAssertEqual(app.buttons["mac.line"].label, "Reconnecting… Demo MacBook Air is asleep")
        XCTAssertTrue(app.staticTexts["Wake your Mac to carry on"].exists, "no wake card")
        XCTAssertTrue(element("Fix share-sheet crash and VoiceOver labels are paused until it wakes").exists)
        XCTAssertFalse(app.textViews["New task"].exists || app.textFields["New task"].exists,
                       "a new task can still be typed while the Mac sleeps")
        XCTAssertTrue(element("Fix share-sheet crash, Paused while your Mac sleeps").exists, "a working session isn't paused")
        let tell = app.buttons["Tell me when it’s back"]
        XCTAssertTrue(tell.exists && app.buttons["Try again"].exists)
        XCTAssertGreaterThanOrEqual(tell.frame.height, 44)
        shot("usage-a2-3-asleep")
        tell.tap()
        XCTAssertTrue(app.buttons["Eden Code will tell you"].waitForExistence(timeout: 5))
        shot("usage-a2-4-asleep-told")
    }

    func testOnTheIPhoneUsageIsNoLongerAtTheEndOfSettingsOrTheQueue() throws {
        launch("settings")
        XCTAssertTrue(app.staticTexts["Macs"].waitForExistence(timeout: 10))
        app.swipeUp()
        pause(0.8)
        XCTAssertFalse(app.staticTexts["Daily cap"].exists, "Settings still ends with Usage")
        app.terminate()
        launch("queue")
        XCTAssertTrue(app.staticTexts["ASKEDEN"].waitForExistence(timeout: 10))
        app.swipeUp()
        pause(0.8)
        XCTAssertFalse(element("5-hour limit").exists, "the Queue still has the usage tiles")
    }

    func testUsageAtTheLargestTextSizeKeepsEveryWord() throws {
        launch("usage", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.staticTexts["usage.today"].waitForExistence(timeout: 10))
        pause(1.5)
        shot("usage-a1-3-largest-text")
        var clipped: [String] = []
        try app.performAccessibilityAudit(for: [.textClipped]) { issue in
            clipped.append(issue.element?.label ?? "?")
            return true
        }
        XCTAssertEqual(clipped, [])
        app.swipeUp()
        pause(0.8)
        shot("usage-a1-4-largest-text-sessions")
    }
}
