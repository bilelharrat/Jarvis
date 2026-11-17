import XCTest

/// Apple's accessibility audit on the screens that had findings in the 2026-11-11 hunt: 44 pt
/// targets (Changes' back and Read aloud, the card's links, "2 files changed") and words cut
/// short at the largest text sizes (the card's and the Changes screen's two buttons, the title).
final class AccessibilityUITests: EdenUITestCase {
    private let biggest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    /// (The iPhone's screens, at its sizes: the iPad's have their own tests.)
    override func setUpWithError() throws {
        try super.setUpWithError()
        try phoneLayout()
    }

    /// The audit's findings of these kinds on the screen now, in words.
    private func findings(_ kinds: XCUIAccessibilityAuditType) throws -> [String] {
        var found: [String] = []
        try app.performAccessibilityAudit(for: kinds) { issue in
            let element = issue.element
            found.append("\(issue.compactDescription): \(element?.label ?? "?") \(element.map { "\($0.frame)" } ?? "")")
            return true
        }
        return found
    }

    func testTargetsAreBigEnough() throws {
        for screen in ["changes:5", "session:6", "session:5"] {
            launch(screen)
            pause(2.5)
            // (A diff's lines are its code's lines, 18 pt each, as in any code view; a tap on one
            // comments on it, and each change has its own 40 pt comment button too.)
            // (The iPhone's input box, 5 A, gives Dictate its 44 pt too.)
            let found = try findings(.hitRegion).filter {
                !$0.contains(": Added ") && !$0.contains(": Removed ") && !$0.contains(": Line ")
            }
            XCTAssertEqual(found, [], "\(screen): \(found.joined(separator: "; "))")
            app.terminate()
        }
    }

    /// A file's own screen (the iPhone's Changes, 2026-11-11): back, Read aloud, the swipe
    /// hint, Keep, Undo, Kept and the folds are 44 pt targets (the lines are code lines, as above).
    func testTheFileScreensTargetsAreBigEnough() throws {
        launch("changes:5")
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'share.js in '")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.buttons["Back to the files"].waitForExistence(timeout: 5))
        pause(1.5)
        let found = try findings(.hitRegion).filter {
            !$0.contains(": Added ") && !$0.contains(": Removed ") && !$0.contains(": Line ")
        }
        XCTAssertEqual(found, [], found.joined(separator: "; "))
    }

    /// A file's own screen at the largest text size: the title, its state, the hint and the
    /// bar keep their words whole.
    func testTheFileScreenKeepsItsWordsAtTheLargestTextSizes() throws {
        launch("changes:5", biggest)
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'share.js in '")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        shot("big-changes-list")
        row.tap()
        XCTAssertTrue(app.buttons["Back to the files"].waitForExistence(timeout: 5))
        pause(1.5)
        shot("big-file-screen")
        // The card starts under the header, which grew with the words (it sat behind it).
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'share.js,'")).firstMatch
        let top = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'web/chat/share.js, '")).firstMatch
        XCTAssertTrue(top.exists, "the card's first line")
        XCTAssertGreaterThanOrEqual(top.frame.minY, title.frame.maxY, "the card's first line is behind the header")
        // A line's comment sheet opens tall and scrolls: its words and Send stay whole. (Before
        // the audit: it may draw the app again at another size, back on the list.)
        let line = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Line 39: '")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        line.tap()
        let send = app.buttons["Send to session"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        pause(1)
        shot("big-comment-sheet")
        // (With the keyboard up: Send comes first, above it.)
        XCTAssertTrue(send.isHittable, "Send to session is off the sheet, or under the keyboard")
        // One above the other, each the sheet's width: side by side they broke "Can-cel".
        let cancel = app.buttons["Cancel"]
        XCTAssertGreaterThan(cancel.frame.width, app.frame.width * 0.75, "Cancel's words broke beside Send")
        XCTAssertGreaterThan(send.frame.width, app.frame.width * 0.75, "Send to session's words broke beside Cancel")
        XCTAssertLessThan(send.frame.maxY, cancel.frame.minY + 1, "the two buttons stand one above the other, Send first")
        cancel.tap()
        XCTAssertTrue(app.buttons["Back to the files"].waitForExistence(timeout: 5))
        pause(1)
        XCTAssertEqual(try findings(.textClipped), [])
    }

    /// At AX3 the approval card shows its line and its whole command at once when they fit
    /// (session 6's do on a 6.1-inch iPhone or bigger): its words scrolled inside the card, the
    /// command one scroll below the line. On an SE they still scroll, under the line. (Past AX3
    /// they scroll on any iPhone: testTheCardKeepsItsButtonsWholeAtAX5.)
    func testTheCardShowsItsCommandWithoutAScrollAtTheLargestTextSize() throws {
        launch("session:6", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        let words = NSPredicate(format: "label BEGINSWITH %@", "Run a database migration. Command: ")
        let top = app.descendants(matching: .any).matching(words).firstMatch
        XCTAssertTrue(top.waitForExistence(timeout: 10))
        pause(1.5)
        shot("big-card-command")
        let scroll = app.otherElements["approval-card"].scrollViews.firstMatch
        if app.frame.height >= 800 {
            if scroll.exists {
                // (The line's button reaches 4 pt past its words above and below, for a 44 pt target.)
                XCTAssertLessThanOrEqual(top.frame.maxY - 4, scroll.frame.maxY + 1, "the command sits below the card's scroll")
                XCTAssertGreaterThanOrEqual(top.frame.minY + 4, scroll.frame.minY - 1, "the line sits above the card's scroll")
            }
        } else {
            // An SE hasn't the room: the command scrolls inside the card, under its line.
            XCTAssertTrue(scroll.exists, "the card's words neither fit nor scroll")
        }
        // A tap on it shows the whole command or its first line: VoiceOver says it's a button.
        XCTAssertTrue(app.buttons.matching(words).firstMatch.exists, "the card's line and command aren't a button for VoiceOver")
        // Deny, Allow and the input box stay on the screen under it.
        for button in [app.buttons["Deny"], app.buttons["Allow, with Face ID"]] {
            XCTAssertTrue(button.isHittable, "\(button.label) went off the screen")
        }
        XCTAssertTrue(app.textFields.firstMatch.isHittable, "the input box went off the screen")
    }

    /// The commit sheet at the largest text size: Cancel and Commit stand one above the other,
    /// each the sheet's width, their words whole.
    func testTheCommitSheetKeepsItsWordsAtTheLargestTextSizes() throws {
        launch("changes:5", biggest)
        let commit = app.buttons["Commit"]
        XCTAssertTrue(commit.waitForExistence(timeout: 10))
        commit.tap()
        let now = app.buttons["commit-now"]
        XCTAssertTrue(now.waitForExistence(timeout: 5))
        pause(1)
        shot("big-commit-sheet")
        let cancel = app.buttons["Cancel"]
        XCTAssertGreaterThan(cancel.frame.width, app.frame.width * 0.75, "Cancel's words broke beside Commit")
        XCTAssertGreaterThan(now.frame.width, app.frame.width * 0.75, "Commit's words broke beside Cancel")
        XCTAssertLessThan(cancel.frame.maxY, now.frame.minY + 1, "the two buttons stand one above the other")
    }

    /// At the largest text size the two-button rows grow for their words, and Changes' title
    /// stays one word (the audit doesn't see a word cut to "Not n…", so this measures: the rows
    /// were a fixed 50 pt, the title broke into "Chan / ges").
    func testNoWordsCutShortAtTheLargestTextSizes() throws {
        launch("session:6", biggest)
        // (The iPhone's small card, 4 A: Deny and Allow grow with their words too.)
        let no = app.buttons["Deny"], yes = app.buttons["Allow, with Face ID"]
        XCTAssertTrue(no.waitForExistence(timeout: 10))
        pause(1.5)
        shot("big-session-6")
        XCTAssertGreaterThanOrEqual(no.frame.height, 46, "Deny was cut to fit")
        XCTAssertEqual(no.frame.height, yes.frame.height, accuracy: 1, "Deny and Allow aren't one height")
        // The title pill's words wrap ("Passkey / sign-in", "Needs your OK · / askeden"), not
        // "Passkey sig…" on one line: four lines of text, well over one line's 44 pt.
        let pill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Passkey sign-in.")).firstMatch
        XCTAssertGreaterThan(pill.frame.height, 110, "the title pill's words were cut to one line each")
        XCTAssertEqual(try findings(.textClipped), [])
        app.terminate()

        // The iPhone's Changes (2026-11-11 redesign): Discard, Commit and Create PR stand one
        // above the other at these sizes, each the screen's width, so no word is cut.
        launch("changes:5", biggest)
        let create = app.buttons["Create PR"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        pause(1.5)
        shot("big-changes-5")
        let bar = ["Discard", "Commit", "Create PR"].map { app.buttons[$0].frame }
        XCTAssertGreaterThan(bar[0].width, app.frame.width * 0.8, "the bar stands in a column")
        XCTAssertLessThan(bar[0].maxY, bar[1].minY + 1)
        XCTAssertLessThan(bar[1].maxY, bar[2].minY + 1)
        let title = app.staticTexts["Changes"]
        XCTAssertLessThan(title.frame.height, 90, "the title broke inside the word")
        XCTAssertEqual(try findings(.textClipped), [])
    }

    // MARK: - Every text size, and Settings › Text size (R3-85)

    /// Settings' rows past the screen aren't made until scrolled to.
    private func reveal(_ element: XCUIElement) -> Bool {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
            pause(0.5)
        }
        return element.exists
    }

    /// At AX5 the card's words scroll inside it (the header, the card and the box are taller
    /// than an iPhone together), and Deny, Allow, its link and the box stay whole, the link
    /// below the buttons, not over them.
    func testTheCardKeepsItsButtonsWholeAtAX5() throws {
        launch("session:6", biggest)
        let no = app.buttons["Deny"], yes = app.buttons["Allow, with Face ID"]
        XCTAssertTrue(no.waitForExistence(timeout: 10))
        pause(1.5)
        shot("big-card-ax5")
        let link = app.buttons["Always for this command"]
        for button in [no, yes, link] {
            XCTAssertTrue(button.isHittable, "\(button.label) went off the screen")
        }
        XCTAssertGreaterThanOrEqual(link.frame.minY, max(no.frame.maxY, yes.frame.maxY) - 1, "the link runs over Deny and Allow")
        XCTAssertTrue(app.textFields.firstMatch.isHittable, "the input box went off the screen")
        XCTAssertGreaterThanOrEqual(app.textFields.firstMatch.frame.minY, link.frame.maxY - 1, "the box is over the card")
    }

    /// Settings' Text size moves the whole app a step at a time on top of the device's size:
    /// Settings stays open while it moves, the screens behind it draw bigger, and "Use This
    /// iPhone's Text Size" puts it back.
    func testSettingsTextSizeMovesTheWholeApp() throws {
        launch(nil)
        let sessions = app.staticTexts["Sessions"]
        XCTAssertTrue(sessions.waitForExistence(timeout: 10))
        let normal = sessions.frame.height
        app.terminate()

        launch("settings")
        let slider = app.sliders["text-size"]
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(reveal(slider), "no Text size in Settings")
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        XCTAssertEqual(slider.value as? String, "This \(device)’s size", "the device's size isn't the default")
        let footer = element("On top of the text size")
        XCTAssertTrue(reveal(footer))
        let before = footer.frame.height
        // (A drag that lands as the screen settles can be lost: once more if so.)
        for _ in 0..<3 where (slider.value as? String) == "This \(device)’s size" {
            slider.adjust(toNormalizedSliderPosition: 1)
            pause(1.5)
            // (Settings grew with it: its rows moved down, and those off the screen aren't made.)
            XCTAssertTrue(app.buttons["Done"].firstMatch.exists, "Settings closed as the size changed")
            XCTAssertTrue(reveal(slider), "the slider went")
        }
        // (Several steps up from the simulator's Large, 7 or 8 as the drag lands. Were the
        // window's new size taken for the device's own, the steps would fall back to none.)
        let moved = slider.value as? String ?? ""
        XCTAssertTrue(moved.hasSuffix("steps larger"), "the slider didn't move the size: \(moved)")
        XCTAssertTrue(reveal(footer))
        shot("settings-text-size-largest")
        XCTAssertGreaterThan(footer.frame.height, before * 1.5, "Settings' own words didn't grow")
        // The screens behind draw at it too: the list's title, once Settings closes.
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(sessions.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(sessions.frame.height, normal * 1.5, "the list didn't grow with Settings' size")
        app.terminate()

        // Kept on the device, and put back by its button.
        let again = XCUIApplication()
        again.launchArguments = ["-EDENCODEFixtures", "YES", "-EDENCODEOpen", "settings"]
        again.launch()
        app = again
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(reveal(slider))
        XCTAssertEqual(slider.value as? String, moved, "the size wasn't kept")
        let reset = app.buttons["Use This \(device)’s Text Size"]
        XCTAssertTrue(reveal(reset), "the size wasn't kept")
        reset.tap()
        pause(1.5)
        XCTAssertTrue(reveal(slider))
        XCTAssertEqual(slider.value as? String, "This \(device)’s size", "the button didn't put it back")
    }

    /// AX5, the largest size, past the app's old AX3 stop: Settings, the Inbox and the iPhone's
    /// terminal keep their words whole and their buttons on screen.
    func testSettingsTheInboxAndTheTerminalAtTheLargestTextSize() throws {
        launch("settings", biggest)
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(reveal(app.sliders["text-size"]), "no Text size in Settings")
        pause(1)
        shot("big-settings")
        XCTAssertTrue(app.buttons["Done"].firstMatch.isHittable, "Settings' Done went off the screen")
        XCTAssertEqual(try findings(.textClipped), [])
        app.terminate()

        launch("inbox", biggest)
        let question = element("Can I add the passkeys table?")
        XCTAssertTrue(question.waitForExistence(timeout: 10), "the Inbox's question was cut short")
        pause(1)
        shot("big-inbox")
        XCTAssertEqual(try findings(.textClipped), [])
        app.terminate()

        guard UIDevice.current.userInterfaceIdiom == .phone else { return }  // (the iPad's terminal is its pane)
        launch("terminal:11", biggest)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        pause(1)
        shot("big-terminal")
        XCTAssertTrue(done.isHittable)
        XCTAssertLessThan(done.frame.height, 100, "Done broke onto two lines")
        XCTAssertTrue(app.buttons["Send to session"].isHittable)
    }
}
