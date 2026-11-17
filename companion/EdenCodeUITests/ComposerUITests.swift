import XCTest

/// The iPhone's input box and approval card (the redesign's 5 A and 4 A, 2026-11-11) on the
/// demo: the card right on the box, which stays and takes the card's answer in words; Deny,
/// Allow (Face ID) and "Always for this command"; Steer and Queue instead while a session
/// works; the model label and its one sheet for the model, effort and mode; 44 pt targets and
/// no words cut short at the largest text size. Pictures (EDEN_SHOTS) for a person to compare
/// with the mockups (04-approval-a, 05-composer-a-1/2/3).
final class ComposerUITests: EdenUITestCase {
    private let biggest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    private var field: XCUIElement { app.textFields["Message Eden Code"] }
    private var label: XCUIElement { app.buttons["model-label"] }

    /// The input box's own button (the keyboard's return key is also "send").
    private func boxButton(_ name: String) -> XCUIElement? {
        let keyboard = app.keyboards.firstMatch
        let top = keyboard.exists ? keyboard.frame.minY : .greatestFiniteMagnitude
        return app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
            .first { $0.frame.maxY <= top + 1 && $0.frame.minY > app.frame.height * 0.5 }
    }

    /// The keyboard's first-use tip (slide to type), which covers the keys on a new simulator.
    private func passTheKeyboardTip() {
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 1) { tip.tap() }
    }

    /// The audit's findings of these kinds on the screen now, in words.
    private func findings(_ kinds: XCUIAccessibilityAuditType) throws -> [String] {
        var found: [String] = []
        try app.performAccessibilityAudit(for: kinds) { issue in
            found.append("\(issue.compactDescription): \(issue.element?.label ?? "?") \(issue.element.map { "\($0.frame)" } ?? "")")
            return true
        }
        return found
    }

    // MARK: - The card (4 A)

    func testThePlusOffersPhotosAndVideosAndAnyFile() throws {
        try phoneLayout()
        launch("session:99")
        let plus = app.buttons["Attach photos, videos or files"]
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "no + in the input bar")
        plus.tap()
        let photos = app.buttons["Photos and videos"], files = app.buttons["Files: documents, audio and video"]
        XCTAssertTrue(photos.waitForExistence(timeout: 5), "no Photos and videos")
        XCTAssertTrue(files.exists, "no Files")
        pause(1)
        shot("composer-attach-menu")
        files.tap()
        // The system's document picker: any file, from Files, iCloud Drive or another app.
        let picker = app.otherElements["Browse"].firstMatch
        let browse = app.buttons["Browse"].firstMatch
        let shown = picker.waitForExistence(timeout: 10) || browse.waitForExistence(timeout: 2)
            || app.navigationBars.firstMatch.waitForExistence(timeout: 2)
        XCTAssertTrue(shown, "the document picker didn't open")
        pause(1)
        shot("composer-attach-files")
    }

    func testTheCardSitsOnTheInputBoxWhichStays() throws {
        try phoneLayout()
        launch("session:6")
        let allow = app.buttons["Allow, with Face ID"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        let deny = app.buttons["Deny"], always = app.buttons["Always for this command"]
        XCTAssertTrue(deny.exists, "no Deny")
        XCTAssertTrue(always.exists, "no Always for this command")
        XCTAssertTrue(element("Run a database migration").exists, "the card's one line")
        XCTAssertTrue(element("wrangler d1 migrations apply eden --remote").exists, "the command")
        pause(1)
        shot("composer-01-approval")
        // The box stays, under the card, and says what typing there does.
        XCTAssertTrue(field.exists, "the input box went")
        XCTAssertEqual(field.placeholderValue, "Or say what to do instead…")
        XCTAssertLessThan(always.frame.maxY, field.frame.minY + 1, "the card isn't above the box")
        XCTAssertFalse(label.exists, "the model label sits between the card and the box")
        // The card: about 153 pt; its answers 44 pt or more (frames come in 1/3 pt).
        let card = app.descendants(matching: .any)["approval-card"]
        XCTAssertTrue(card.exists)
        XCTAssertLessThan(card.frame.height, 175, "the card is taller than the mockup's 153 pt: \(card.frame)")
        for button in [allow, deny, always] {
            XCTAssertGreaterThanOrEqual(button.frame.height, 43.6, "\(button.label) is under 44 pt")
        }
        XCTAssertGreaterThan(allow.frame.width, deny.frame.width, "Allow is the wider")
        XCTAssertEqual(try findings(.hitRegion), [])
    }

    func testWordsTypedUnderTheCardAnswerIt() throws {
        try phoneLayout()
        launch("session:6")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        passTheKeyboardTip()
        field.typeText("Use a new migration file instead")
        try XCTUnwrap(boxButton("Send"), "no Send under the card").tap()
        // The demo's next card (a question) comes up in its place: the first was answered.
        XCTAssertTrue(element("Which sign-in should the button use?").waitForExistence(timeout: 5), "the card wasn't answered")
        XCTAssertFalse(element("Run a database migration").exists)
        // (An empty field's value reads as its prompt.) Under a question, the box says its words answer it.
        XCTAssertNotEqual(field.value as? String, "Use a new migration file instead", "the words stayed in the box")
        XCTAssertEqual(field.placeholderValue, "Or answer in your own words…")
        // (The keyboard down, for the picture.)
        app.swipeDown(velocity: .fast)
        pause(1)
        shot("composer-02-question-card")
        // Its options answer it; with nothing waiting the label is back over the box, and the
        // session works on (the demo's: "Writing the passkeys table"), so the box steers.
        app.buttons["Passkey first"].tap()
        XCTAssertTrue(label.waitForExistence(timeout: 5), "the label didn't come back")
        wait("the box to offer Stop, the session working on") { self.boxButton("Stop") != nil }
        XCTAssertEqual(field.placeholderValue, "Steer or reply…")
    }

    func testAlwaysForThisCommandAnswersTheCard() throws {
        try phoneLayout()
        // (The simulator's passcode isn't ours: Face ID is skipped, as MacWindowView's tests do.)
        launch("session:6", ["-EDENCODESkipUnlock", "YES"])
        let always = app.buttons["Always for this command"]
        XCTAssertTrue(always.waitForExistence(timeout: 10))
        always.tap()
        XCTAssertTrue(element("Which sign-in should the button use?").waitForExistence(timeout: 5), "the card wasn't answered")
    }

    func testAllowAnswersTheCard() throws {
        launch("session:6", ["-EDENCODESkipUnlock", "YES"])
        let allow = app.buttons["Allow, with Face ID"]
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        allow.tap()
        XCTAssertTrue(element("Which sign-in should the button use?").waitForExistence(timeout: 5), "the card wasn't answered")
    }

    // MARK: - The box (5 A)

    func testTypingWhileItWorksOffersSteerAndQueueInstead() throws {
        try phoneLayout()
        launch("session:5")
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        XCTAssertEqual(label.label, "Model, effort and mode: Opus 5.5, Medium effort")
        XCTAssertNotNil(boxButton("Stop"), "an empty box while it works offers Stop")
        field.tap()
        passTheKeyboardTip()
        field.typeText("Also check the iPad layout before you commit")
        let steer = app.buttons["Steer: send into the running step"]
        let queue = app.buttons["Queue instead"]
        XCTAssertTrue(steer.waitForExistence(timeout: 3), "no Steer while it works")
        XCTAssertTrue(queue.exists, "no Queue instead beside Steer")
        XCTAssertLessThan(queue.frame.maxY, field.frame.minY, "Queue instead isn't above the box")
        XCTAssertNil(boxButton("Send"), "Send beside Steer")
        XCTAssertNil(boxButton("Stop"), "Stop with words typed")
        pause(0.6)
        shot("composer-03-typing-while-working")
        XCTAssertEqual(try findings(.hitRegion), [])
        queue.tap()
        XCTAssertTrue(element("Queued").waitForExistence(timeout: 5), "the message left without a word")
        XCTAssertFalse(queue.exists, "Queue instead stayed with the box empty")
        XCTAssertNotNil(boxButton("Stop"), "the empty box doesn't offer Stop again")
    }

    func testSteerSendsIntoTheRunningStep() throws {
        launch("session:5")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        passTheKeyboardTip()
        field.typeText("Use the other API")
        let steer = app.buttons["Steer: send into the running step"]
        XCTAssertTrue(steer.waitForExistence(timeout: 3))
        steer.tap()
        XCTAssertTrue(element("Steered into the running step").waitForExistence(timeout: 5))
    }

    func testTheLabelOpensOneSheetForTheModelEffortAndMode() throws {
        try phoneLayout()
        launch("session:5")
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        label.tap()
        XCTAssertTrue(element("This session").waitForExistence(timeout: 5), "no sheet")
        XCTAssertTrue(element("Applies from the next step").exists)
        XCTAssertTrue(element("Picks the model and effort for each message").exists, "no Model Router")
        XCTAssertTrue(element("More models").exists)
        let opus = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Claude Opus 5.5")).firstMatch
        XCTAssertTrue(opus.exists)
        XCTAssertTrue(opus.isSelected, "the session's model isn't checked")
        XCTAssertTrue(app.buttons["Medium"].isSelected, "the session's effort isn't picked")
        pause(0.8)
        shot("composer-04-sheet")
        // An effort, then the modes (Bypass can be under the fold: the list makes its rows as
        // they come; a first swipe may only lift the sheet to its full height).
        app.buttons["High"].tap()
        let bypass = element("Runs anything without asking")
        for _ in 0..<4 where !bypass.exists {
            app.swipeUp(velocity: .slow)
            pause(0.5)
        }
        XCTAssertTrue(bypass.exists, "no Bypass permissions")
        let plan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Plan")).firstMatch
        XCTAssertTrue(plan.exists)
        plan.tap()
        app.buttons["settings-done"].tap()
        wait("the label to say High and Plan") {
            self.label.exists && self.label.label == "Model, effort and mode: Opus 5.5, High effort, Plan mode"
        }
        pause(0.5)
        shot("composer-05-label-plan")
    }

    func testMoreModelsPicksAModelFromTheRest() throws {
        try phoneLayout()
        launch("session:4")
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        label.tap()
        let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "More models")).firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let kimi = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kimi K2.7 Code")).firstMatch
        XCTAssertTrue(kimi.waitForExistence(timeout: 5))
        let gemini = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Gemini 4 Argon")).firstMatch
        XCTAssertFalse(gemini.isEnabled, "a model without its key can be picked")
        kimi.tap()
        app.buttons["settings-done"].tap()
        wait("the label to say Kimi") { self.label.exists && self.label.label.hasPrefix("Model, effort and mode: Kimi K2.7 Code") }
    }

    func testAtRestTheRoundButtonReadsTheLastReplyAloud() throws {
        try phoneLayout()
        launch("session:4")
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        XCTAssertEqual(label.label, "Model, effort and mode: Sonnet 5.5, Medium effort")
        XCTAssertNotNil(boxButton("Read the last reply aloud"), "no Talk at rest")
        XCTAssertNil(boxButton("Stop"))
        XCTAssertTrue(app.buttons["Attach photos, videos or files"].exists, "no +")
        XCTAssertTrue(app.buttons["Dictate"].exists, "no mic")
        pause(0.8)
        shot("composer-06-rest")
        XCTAssertEqual(try findings(.hitRegion), [])
    }

    // MARK: - The largest text size (AX3: the app's cap)

    func testNoWordsCutShortAtTheLargestTextSize() throws {
        try phoneLayout()
        launch("session:6", biggest)
        XCTAssertTrue(app.buttons["Allow, with Face ID"].waitForExistence(timeout: 10))
        pause(1.5)
        shot("composer-07-big-approval")
        XCTAssertEqual(try findings(.textClipped), [])
        // (The audit doesn't see a word cut to "…": measured. The link wraps rather than end in
        // "Always for this com…" (no line limit); at the app's cap, AX3, it fits on one line
        // short of the card's width, where a line cut short would take all of it (the card's
        // 14 pt sides). Deny and Allow keep one height.)
        let always = app.buttons["Always for this command"]
        let card = app.descendants(matching: .any)["approval-card"]
        XCTAssertGreaterThanOrEqual(always.frame.height, 44)
        XCTAssertTrue(always.frame.height > 60 || always.frame.width < card.frame.width - 28 - 4,
                      "the link was cut short: \(always.frame), the card \(card.frame)")
        XCTAssertEqual(app.buttons["Deny"].frame.height, app.buttons["Allow, with Face ID"].frame.height, accuracy: 1)
        // The card and the box both fit, one over the other (at first the card's link ran over
        // its buttons and the box): the card's words scroll inside it, the command among them.
        XCTAssertLessThanOrEqual(card.frame.maxY, field.frame.minY, "the card runs into the input box: \(card.frame), \(field.frame)")
        XCTAssertLessThanOrEqual(app.buttons["Deny"].frame.maxY, always.frame.minY + 1, "the link runs over Deny")
        XCTAssertTrue(element("wrangler d1 migrations apply eden --remote").exists, "the command")
        app.terminate()

        launch("session:5", biggest + ["-EDENCODETyped", "Also check the iPad layout"])
        let queue = app.buttons["Queue instead"]
        XCTAssertTrue(queue.waitForExistence(timeout: 10))
        pause(1.5)
        shot("composer-08-big-working")
        XCTAssertEqual(try findings(.textClipped), [])
        // Steer keeps its word whole (it was "St…"); the label and Queue instead stack.
        let steer = app.buttons["Steer: send into the running step"]
        XCTAssertGreaterThan(steer.frame.width, 120, "Steer was cut short: \(steer.frame)")
        XCTAssertGreaterThan(queue.frame.minY, label.frame.maxY - 1, "the label and Queue instead don't stack")
        app.terminate()

        // The sheet: its title and subtitle stay whole in its bar, above the list (they ran over
        // it, "Applies from the…").
        launch("session:5", biggest + ["-EDENCODEModels", "YES"])
        let subtitle = element("Applies from the next step")
        XCTAssertTrue(subtitle.waitForExistence(timeout: 10), "no sheet")
        pause(1.5)
        shot("composer-09-big-sheet")
        let heading = app.staticTexts["Model"]
        XCTAssertTrue(heading.exists)
        XCTAssertLessThanOrEqual(subtitle.frame.maxY, heading.frame.minY + 1, "the sheet's title runs over its list: \(subtitle.frame), \(heading.frame)")
    }
}
