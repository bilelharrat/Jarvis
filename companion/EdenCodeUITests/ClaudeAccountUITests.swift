import XCTest

/// A session held by the weekly stop on its Claude account, as the owner's was on 2026-11-20
/// (the demo's session 98: "Claude account 3" past the stop, three messages from the phone
/// waiting). The phone says why and when it frees up, shows the messages that wait, and
/// Switch account frees it: the messages go in.
final class ClaudeAccountUITests: EdenUITestCase {
    private var banner: XCUIElement { app.descendants(matching: .any)["hold-words"] }
    private var waiting: XCUIElementQuery { app.descendants(matching: .any).matching(identifier: "waiting-message") }

    func testAHeldSessionSaysWhyAndSwitchingAccountSendsItsMessages() throws {
        launch("session:98")
        XCTAssertTrue(shows(banner, within: 10))
        XCTAssertTrue(banner.label.contains("On hold: Claude account 3 is past your weekly stop"), banner.label)
        XCTAssertTrue(banner.label.contains("3 messages wait for it"), banner.label)
        XCTAssertTrue(banner.label.contains("It frees up"), banner.label)
        wait("the three waiting messages") { waiting.count == 3 }
        XCTAssertTrue(waiting.element(boundBy: 2).label.contains("Are you there?"), waiting.element(boundBy: 2).label)
        XCTAssertTrue(app.buttons["session-title"].label.contains("On hold"), app.buttons["session-title"].label)
        pause(0.5)
        shot("phone-accounts-1-held")

        app.buttons["hold-switch-account"].tap()
        let own = app.buttons["account-own"], three = app.buttons["account-6a9beaf2"], automatic = app.buttons["account-automatic"]
        XCTAssertTrue(shows(own))
        XCTAssertTrue(own.label.contains("Week 44% used"), own.label)
        XCTAssertTrue(three.label.contains("Claude account 3"), three.label)
        XCTAssertTrue(three.label.contains("past your 85% stop"), three.label)
        XCTAssertTrue(automatic.isSelected)
        XCTAssertTrue(automatic.label.contains("now Claude account 3"), automatic.label)
        pause(0.5)
        shot("phone-accounts-2-picker")

        own.tap()
        // The sheet closes with the Mac's answer; the banner goes, the messages go in.
        wait("the banner to go") { !banner.exists }
        wait("the waiting messages to go in") { waiting.count == 0 }
        XCTAssertTrue(shows(element("You: Are you there?")))
        pause(0.8)
        shot("phone-accounts-3-switched")
    }

    /// Findable without the banner: the model sheet (the label above the input box) has the
    /// session's Claude account under its models; a pick there checks at once.
    func testTheModelSheetHasTheSessionsClaudeAccount() throws {
        try phoneLayout()
        launch("session:98")
        XCTAssertTrue(shows(banner, within: 10))
        app.buttons["model-label"].tap()
        let link = app.buttons["claude-account-link"]
        XCTAssertTrue(shows(link))
        XCTAssertTrue(link.label.contains("Automatic · Claude account 3"), link.label)
        shot("phone-accounts-4-model-sheet")
        link.tap()
        let own = app.buttons["account-own"]
        XCTAssertTrue(shows(own))
        own.tap()
        wait("the pick to be checked") { own.isSelected }
        // (The banner under the sheet goes with the Mac's answer.)
        wait("the banner to go") { !banner.exists }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(shows(link))
        XCTAssertTrue(link.label.contains(DemoAccount.own), link.label)
        app.buttons["settings-done"].tap()
        wait("the waiting messages to go in") { waiting.count == 0 }
    }

    /// At the largest text size the banner's words wrap (none cut) and Switch account stays a
    /// button in reach; the picker's rows keep their words.
    func testAtTheLargestTextSizeTheBannerAndThePickerKeepTheirWords() throws {
        try phoneLayout()
        launch("session:98", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(shows(banner, within: 10))
        let button = app.buttons["hold-switch-account"]
        XCTAssertTrue(button.isHittable)
        pause(0.8)
        shot("phone-accounts-5-big-held")
        XCTAssertEqual(try clipped(inside: banner.frame), [])
        button.tap()
        let three = app.buttons["account-6a9beaf2"]
        XCTAssertTrue(shows(three))
        pause(0.8)
        shot("phone-accounts-6-big-picker")
        XCTAssertEqual(try clipped(inside: app.frame), [])
    }

    /// The demo's own account (DemoBackend.accounts[0]; the UI tests can't see the app's code).
    private enum DemoAccount { static let own = "you@example.com" }

    /// The audit's cut words inside a frame.
    private func clipped(inside area: CGRect) throws -> [String] {
        var found: [String] = []
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            guard let element = issue.element else { return true }
            if area.insetBy(dx: -2, dy: -2).contains(element.frame) {
                found.append("\(issue.compactDescription): \(element.label) \(element.frame)")
            }
            return true
        }
        return found
    }
}
