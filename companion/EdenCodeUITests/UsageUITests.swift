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
        try phoneLayout()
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
        for words in ["of your $20.00 daily cap", "At API prices. Claude’s share is covered by your plan.", "Claude",
                      "Sessions today"] {
            XCTAssertTrue(app.staticTexts[words].exists, "no “\(words)”")
        }
        for model in ["Opus 5.5, $2.20", "Sonnet 5.5, $1.69", "GPT-6.1 Sol, $0.50", "Haiku 5, $0.12"] {
            XCTAssertTrue(element(model).exists, "no bar for \(model)")
        }
        XCTAssertTrue(element("5-hour limit, 38% used").exists)
        XCTAssertTrue(element("Weekly limit, 61% used").exists)
        XCTAssertTrue(element("Resets in 1 h 39 min").exists, "the 5-hour limit doesn't say when it resets")
        shot("usage-a1-1-top")
        // (Every subscription's limits come first now: the sessions are further down.)
        let row = element("Fix share-sheet crash, Opus 5.5 · 38 min so far, $1.42")
        scroll(to: row)
        XCTAssertTrue(row.exists, "no row for the session working now")
        XCTAssertTrue(element("Passkey sign-in, Sonnet 5.5 · 18 min, waiting for you, $0.61").exists)
        let last = element("Chat list redesign, Sonnet 5.5 · 9 min")
        scroll(to: last)
        pause(0.8)
        shot("usage-a1-2-sessions")
        // A session's row opens it (and Usage goes).
        last.tap()
        wait("the session to open") { !self.app.staticTexts["usage.today"].exists }
        XCTAssertTrue(element("Chat list redesign").waitForExistence(timeout: 5))
    }

    func testCloseToALimitTheButtonShowsTheLimitInOrange() throws {
        try phoneLayout()
        openHome(["-EDENCODEUsageNear", "YES"])
        // (Among several subscriptions the button names whose limit it is.)
        XCTAssertEqual(usageButton.label, "Usage: 86% of the Claude 5-hour limit used (you@example.com)")
        shot("usage-a3-2-near-limit")
        usageButton.tap()
        XCTAssertTrue(app.staticTexts["usage.today"].waitForExistence(timeout: 10))
        pause(1)
        XCTAssertTrue(element("5-hour limit, 86% used").exists)
        XCTAssertTrue(element("Resets in 24 min").exists)
        shot("usage-a3-3-limit-in-usage")
    }

    /// Every subscription's limits (build 15), on the demo: under "Claude" its two accounts,
    /// each named over its own card (you@example.com's 38 % and 61 %; work@example.com's 5-hour
    /// limit with only a status, "Under 75%", and its numbers "As of 2 h ago"), then "Codex"
    /// (one account, unnamed: 5-hour 9 %, weekly 13 %), then the sessions. Pictures:
    /// usage-limits-1 (Claude) and -2 (Codex), light and dark, as the run's EDEN_SHOTS says.
    func testEveryProvidersLimitsGroupedByProviderThenAccount() throws {
        launch("usage")
        XCTAssertTrue(app.staticTexts["usage.today"].waitForExistence(timeout: 10), "Usage didn't open")
        pause(1)
        let claude = app.staticTexts["Claude"], codex = app.staticTexts["Codex"]
        let you = app.staticTexts["you@example.com"], work = app.staticTexts["work@example.com"]
        for (what, heading) in [("Claude", claude), ("Codex", codex), ("you@example.com", you), ("work@example.com", work)] {
            XCTAssertTrue(heading.exists, "no “\(what)”")
        }
        let limits = [
            ("you: 5-hour", limit("5-hour limit, 38% used. Resets in 1 h 39 min")),
            ("you: weekly", limit("Weekly limit, 61% used")),
            ("work: 5-hour, a status only", limit("5-hour limit, Under 75%")),
            ("work: weekly", limit("Weekly limit, 24% used")),
            ("Codex: 5-hour", limit("5-hour limit, 9% used")),
            ("Codex: weekly", limit("Weekly limit, 13% used")),
        ]
        for (what, row) in limits {
            XCTAssertTrue(row.exists, "no limit for \(what)")
        }
        // In order: Claude, its first account and its two limits, the second account and its
        // two, then Codex and its two.
        let order = [claude, you, limits[0].1, limits[1].1, work, limits[2].1, limits[3].1, codex, limits[4].1, limits[5].1]
        for (above, below) in zip(order, order.dropFirst()) {
            XCTAssertLessThan(above.frame.minY, below.frame.minY, "“\(above.label)” isn't above “\(below.label)”")
        }
        // The second account's numbers are 2 hours old; the first's and Codex's are fresh.
        XCTAssertTrue(limits[2].1.label.hasSuffix("As of 2 hours ago"), limits[2].1.label)
        XCTAssertTrue(limits[3].1.label.hasSuffix("As of 2 hours ago"), limits[3].1.label)
        for row in [limits[0].1, limits[1].1, limits[4].1, limits[5].1] {
            XCTAssertFalse(row.label.contains("As of"), row.label)
        }
        // The Codex weekly limit resets days away: the day as the owner wrote it ("Resets Tue
        // 1:14 PM"), in full for VoiceOver.
        XCTAssertTrue(limits[5].1.label.contains("day 1:14") && limits[5].1.label.contains(". Resets "), limits[5].1.label)
        shot("usage-limits-1")
        scroll(to: limits[5].1)
        pause(0.6)
        shot("usage-limits-2")
    }

    /// The iPad keeps its usage at the end of Settings (its layout as before): each limit on its
    /// row, named with its provider and account among several (build 15), its figure or status.
    func testOnTheIPadSettingsNamesEachSubscriptionsLimits() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("on the iPhone, usage is the Usage page") }
        launch("settings")
        XCTAssertTrue(app.staticTexts["Macs"].waitForExistence(timeout: 10))
        let rows = ["Claude 5-hour limit (you@example.com)", "Claude weekly limit (you@example.com)",
                    "Claude 5-hour limit (work@example.com)", "Claude weekly limit (work@example.com)",
                    "Codex 5-hour limit", "Codex weekly limit"]
        scroll(to: element(rows[5]))
        pause(0.6)
        for row in rows {
            XCTAssertTrue(element(row).exists, "no row for \(row)")
        }
        // (The row's value, or its own words, as SwiftUI gives a form's row.)
        let status = element(rows[2])
        XCTAssertTrue(app.staticTexts["Under 75%"].exists || (status.value as? String)?.contains("Under 75%") == true,
                      "the limit with only a status has no words")
        shot("ipad-settings-usage")
    }

    /// A limit's row on the Usage page: its words, as VoiceOver reads them, begin so.
    private func limit(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    /// Scrolls the page up until the element is wholly on the screen (at most six swipes).
    private func scroll(to element: XCUIElement) {
        for _ in 0..<6 where !onScreen(element) {
            app.swipeUp()
            pause(0.6)
        }
    }

    func testTheMacsLineOnTheSameNetworkAndThroughTheRelay() throws {
        try phoneLayout()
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
        try phoneLayout()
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
        try phoneLayout()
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

    /// At the largest text size (AX3, the app's cap) every word of the page stays whole,
    /// screen by screen down to the sessions: each limit's name over its figure or status, the
    /// accounts' addresses wrapping rather than ending in "…".
    /// (Apple's audit draws the page again at other sizes, which takes it back to the top: it
    /// looks at the top and at the end; the pictures go down the page in between.)
    func testUsageAtTheLargestTextSizeKeepsEveryWord() throws {
        try phoneLayout()
        launch("usage", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.staticTexts["usage.today"].waitForExistence(timeout: 10))
        pause(1.5)
        var clipped: [String] = []
        func audit() throws {
            try app.performAccessibilityAudit(for: [.textClipped]) { issue in
                let found = "\(issue.compactDescription): \(issue.element?.label ?? "?")"
                if !clipped.contains(found) { clipped.append(found) }
                return true
            }
        }
        try audit()
        pause(1)
        shot("usage-ax3-1")
        // Down the limits (Claude's two accounts, then Codex), a screen at a time, to the sessions.
        let last = element("Chat list redesign")
        var index = 1
        while index < 12 && !onScreen(last) {
            index += 1
            app.swipeUp()
            pause(0.8)
            shot("usage-ax3-\(index)")
        }
        XCTAssertTrue(onScreen(last), "the page didn't scroll to its last session")
        try audit()
        XCTAssertEqual(clipped, [])
        // Each account's address stays on the screen's width (it breaks where it must, never "…").
        for address in ["you@example.com", "work@example.com"] {
            let words = app.staticTexts[address]
            XCTAssertTrue(words.exists, "no \(address)")
            XCTAssertLessThanOrEqual(words.frame.maxX, app.frame.maxX, "\(address) runs off the screen")
        }
    }

    /// The element is wholly on the screen.
    private func onScreen(_ element: XCUIElement) -> Bool {
        element.exists && app.frame.contains(element.frame)
    }
}
