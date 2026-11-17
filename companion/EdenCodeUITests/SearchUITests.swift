import XCTest

/// The search as a hand uses it, on the demo's sample data: opened full screen from the list's
/// field (the redesign's 2 A), the recent sessions before anything is typed, the words typed,
/// the Mac's answer in ⌘K's groups two rows each with Show all, a group still being searched
/// saying so, a session opened from it, a file keeping the search to its project. Pictures at
/// the mockups' moments (02-search-a, a-2, a-3) go to EDEN_SHOTS.
final class SearchUITests: EdenUITestCase {
    /// The demo on its list, with the search opened from the list's field.
    @discardableResult
    private func openSearch(_ extra: [String] = []) -> XCUIElement {
        launch(nil, extra)
        let open = app.buttons["Search sessions, chats and code"]
        XCTAssertTrue(open.waitForExistence(timeout: 20), "no search on the list")
        open.tap()
        let field = app.textFields["Search sessions, chats and code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no search field")
        return field
    }

    private func labelled(startingWith words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
    }

    private func count(startingWith words: String) -> Int {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", words)).count
    }

    /// The session's title pill: its words start with the name and a full stop.
    private func titlePill(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ".")).firstMatch
    }

    // MARK: - Before anything is typed (02-search-a-2)

    func testBeforeTypingTheRecentSessionsShowWithWhatTheyDo() throws {
        try phoneLayout()
        let field = openSearch()
        XCTAssertTrue(app.staticTexts["Recent"].waitForExistence(timeout: 5), "no Recent")
        wait("the keyboard") { self.app.keyboards.firstMatch.exists }
        // VoiceOver keeps to the search: it is one modal element (an alert to the UI tests) with
        // the field, Close and the rows in it, and nothing else is. (The tests' queries still
        // find the list under it: they don't keep to a modal element as VoiceOver does.)
        XCTAssertEqual(app.alerts.count, 1, "the search isn't one modal element")
        let modal = app.alerts.firstMatch
        XCTAssertTrue(modal.textFields["Search sessions, chats and code"].exists, "the field isn't in the modal search")
        XCTAssertTrue(modal.buttons["Close search"].exists, "Close isn't in the modal search")
        XCTAssertTrue(modal.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Session: Passkey sign-in")).firstMatch.exists,
                      "the recent sessions aren't in the modal search")
        // The ones at work first, then the newest first; a word only for Working, Needs your OK
        // and Failed.
        let share = labelled(startingWith: "Session: Fix share-sheet crash")
        let voice = labelled(startingWith: "Session: VoiceOver labels")
        let passkey = labelled(startingWith: "Session: Passkey sign-in")
        let chat = labelled(startingWith: "Session: Chat list redesign")
        XCTAssertTrue(share.waitForExistence(timeout: 5), "no recent sessions")
        XCTAssertEqual(share.label, "Session: Fix share-sheet crash. askeden · Working")
        XCTAssertEqual(passkey.label, "Session: Passkey sign-in. askeden · Needs your OK")
        XCTAssertEqual(chat.label, "Session: Chat list redesign. eden messenger")
        XCTAssertLessThan(share.frame.minY, voice.frame.minY)
        XCTAssertLessThan(voice.frame.minY, passkey.frame.minY)
        XCTAssertLessThan(passkey.frame.minY, chat.frame.minY)
        pause(0.8)
        shot("search-01-before-typing")
        chat.tap()
        XCTAssertTrue(titlePill("Chat list redesign").waitForExistence(timeout: 5), "the recent session didn't open")
        XCTAssertFalse(field.exists)
    }

    // MARK: - The results (02-search-a)

    func testTheResultsComeInTheMacsGroupsTwoEachWithShowAll() throws {
        try phoneLayout()
        let field = openSearch()
        field.typeText("passkey")
        XCTAssertTrue(app.staticTexts["Symbols"].waitForExistence(timeout: 10), "no Symbols group")
        // (The search's own titles, in its scroll view: the UI tests' queries also find the list
        // under it, its "Sessions" too; they don't keep to a modal element as VoiceOver does.)
        let titles = ["Sessions", "Chats", "Files", "Code", "Symbols"].map { app.scrollViews.staticTexts[$0] }
        for (above, below) in zip(titles, titles.dropFirst()) {
            XCTAssertLessThan(above.frame.minY, below.frame.minY, "\(above.label) isn't above \(below.label)")
        }
        XCTAssertEqual(labelled(startingWith: "Session: Passkey sign-in").label, "Session: Passkey sign-in. askeden · Needs your OK")
        // Who wrote each message, as ⌘K says it.
        XCTAssertTrue(labelled(startingWith: "Chat in Passkey sign-in. You: Add passkey sign-in to the site.").exists, "no You: message")
        XCTAssertTrue(labelled(startingWith: "Chat in Passkey sign-in. Eden Code: Done with the code.").exists, "no Eden Code: reply")
        // Two rows a group, the rest behind Show all.
        XCTAssertEqual(count(startingWith: "File "), 2)
        XCTAssertTrue(labelled(startingWith: "File worker/src/auth/passkey.ts").exists)
        XCTAssertTrue(labelled(startingWith: "File migrations/0042_passkeys.sql").exists)
        XCTAssertTrue(app.buttons["Show all 4 files"].exists, "no Show all on Files")
        XCTAssertTrue(app.buttons["Show all 6 lines of code"].exists, "no Show all on Code")
        XCTAssertTrue(app.buttons["Show all 3 chats"].exists, "no Show all on Chats")  // (02-search-a: "Show all 5")
        XCTAssertTrue(labelled(startingWith: "Code in worker/src/auth/passkey.ts, line 18").exists)
        XCTAssertTrue(labelled(startingWith: "Function verifyPasskey in worker/src/auth/passkey.ts, line 18").exists)
        XCTAssertTrue(labelled(startingWith: "Class PasskeyStore in worker/src/auth/store.ts, line 7").exists)
        // The Search key puts the keyboard away: the whole answer in sight (02-search-a).
        field.typeText("\n")
        wait("the keyboard to go") { !self.app.keyboards.firstMatch.exists }
        pause(0.8)
        shot("search-02-results")
        app.buttons["Show all 4 files"].tap()
        XCTAssertTrue(labelled(startingWith: "File docs/passkeys.md").waitForExistence(timeout: 3), "Show all didn't show them all")
        XCTAssertEqual(count(startingWith: "File "), 4)
        XCTAssertTrue(app.buttons["Show fewer files"].exists)
        pause(0.5)
        shot("search-03-show-all-files")
        app.buttons["Show fewer files"].tap()
        wait("two files again") { self.count(startingWith: "File ") == 2 }
        // A chat opens its session.
        labelled(startingWith: "Chat in Passkey sign-in. You:").tap()
        XCTAssertTrue(titlePill("Passkey sign-in").waitForExistence(timeout: 5), "the chat didn't open its session")
        XCTAssertFalse(field.exists)
    }

    /// The code takes a while (a big project's git grep, -EDENCODESearchSlowCode): Code says
    /// "Searching…" on its title, with the lines found so far, and everything already found
    /// can be tapped (02-search-a-3, then 02-search-a with the keyboard away).
    func testAGroupStillBeingSearchedSaysSoAndTheRestCanBeTapped() throws {
        try phoneLayout()
        let field = openSearch(["-EDENCODESearchSlowCode", "30000"])
        field.typeText("passkey")
        let busy = app.descendants(matching: .any)["Still searching the code"]
        XCTAssertTrue(busy.waitForExistence(timeout: 10), "Code doesn't say it's still searched")
        XCTAssertFalse(app.buttons["Show all 2 lines of code"].exists)
        XCTAssertTrue(labelled(startingWith: "Code in worker/src/auth/passkey.ts, line 18").exists, "the lines found so far aren't shown")
        XCTAssertFalse(app.descendants(matching: .any)["Still searching the files"].exists, "Files says it's still searched")
        pause(0.8)
        shot("search-04-typing-code-still-searched")
        field.typeText("\n")
        wait("the keyboard to go") { !self.app.keyboards.firstMatch.exists }
        XCTAssertTrue(busy.exists, "the Search key stopped the code's search")
        pause(0.8)
        shot("search-05-results-code-still-searched")
        labelled(startingWith: "File worker/src/auth/passkey.ts").tap()
        XCTAssertTrue(app.buttons["Only askeden"].waitForExistence(timeout: 5), "a file tapped while the code was searched did nothing")
    }

    func testASearchFindsTheSessionAndItsMessagesAndOpensIt() throws {
        try phoneLayout()
        let field = openSearch()
        field.typeText("share")
        XCTAssertTrue(app.staticTexts["Chats"].waitForExistence(timeout: 10), "no Chats group")
        XCTAssertTrue(app.staticTexts["Sessions"].exists)
        shot("search-06-share")
        let session = labelled(startingWith: "Session: Fix share-sheet crash")
        XCTAssertTrue(session.exists, "no session row")
        XCTAssertTrue(labelled(startingWith: "Chat in Fix share-sheet crash").exists, "no chat row")
        session.tap()
        // The session fills the screen: its title pill says so, and the search has gone.
        XCTAssertTrue(titlePill("Fix share-sheet crash").waitForExistence(timeout: 10), "the session didn't open")
        XCTAssertFalse(field.exists)
    }

    /// A file, a line of code or a symbol: the list of sessions narrowed to its project.
    func testAFileKeepsTheSearchToItsProject() throws {
        try phoneLayout()
        let field = openSearch()
        field.typeText("cart")
        XCTAssertTrue(app.staticTexts["Files"].waitForExistence(timeout: 10), "no Files group")
        XCTAssertTrue(app.staticTexts["Code"].exists)
        XCTAssertTrue(app.staticTexts["Symbols"].exists)
        XCTAssertTrue(labelled(startingWith: "Code in src/checkout/cart.ts, line 1").exists, "no code row")
        XCTAssertTrue(labelled(startingWith: "Function cartTotal in src/checkout/cart.ts").exists, "no symbol row")
        shot("search-07-cart")
        labelled(startingWith: "File src/checkout/cart.ts").tap()
        let chip = app.buttons["Only askeden"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "no project chip")
        // All of the project's sessions, not two of them.
        for name in ["Fix share-sheet crash", "Passkey sign-in", "VoiceOver labels", "No-zoom lock for iPad"] {
            XCTAssertTrue(labelled(startingWith: "Session: \(name)").exists, "askeden's \(name) isn't listed")
        }
        XCTAssertFalse(labelled(startingWith: "Session: Chat list redesign").exists, "another project's session is listed")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show all'")).firstMatch.exists)
        // (Nor a Show less: the whole list is already there.)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show fewer'")).firstMatch.exists,
                       "Show less on a project's whole list")
        shot("search-08-project")
        chip.tap()
        XCTAssertFalse(chip.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Recent"].waitForExistence(timeout: 3), "✕ on the project didn't go back to the recent sessions")
    }

    /// Close (✕ beside the field) puts the search away and the list is back, nothing typed.
    func testClosingTheSearchBringsTheListBack() throws {
        try phoneLayout()
        let field = openSearch()
        field.typeText("share")
        XCTAssertTrue(app.staticTexts["Chats"].waitForExistence(timeout: 10), "no Chats group")
        app.buttons["Close search"].tap()
        XCTAssertTrue(labelled(startingWith: "Passkey sign-in,").waitForExistence(timeout: 5), "the list didn't come back")
        XCTAssertFalse(field.exists)
        app.buttons["Search sessions, chats and code"].tap()
        let again = app.textFields["Search sessions, chats and code"]
        XCTAssertTrue(again.waitForExistence(timeout: 5))
        XCTAssertNotEqual(again.value as? String, "share", "the words stayed after Close")
    }

    // MARK: - Every size, every finger

    /// At the largest text size (AX5; the search field itself stops at AX3) nothing is cut: the recent sessions and
    /// the results wrap, and the group titles put Show all and Searching… under them.
    func testTheLargestTextSizeCutsNoWords() throws {
        try phoneLayout()
        let big = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch("search", big)
        XCTAssertTrue(app.staticTexts["Recent"].waitForExistence(timeout: 10))
        pause(1.5)
        shot("search-09-big-before-typing")
        var clipped: [String] = []
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            clipped.append("recent: \(issue.compactDescription): \(issue.element?.label ?? "?")")
            return true
        }
        app.terminate()
        launch("search", big + ["-EDENCODESearch", "passkey", "-EDENCODESearchSlowCode", "30000"])
        XCTAssertTrue(app.staticTexts["Chats"].waitForExistence(timeout: 10))
        pause(1.5)
        shot("search-10-big-results")
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            clipped.append("results: \(issue.compactDescription): \(issue.element?.label ?? "?")")
            return true
        }
        app.swipeUp()
        pause(1)
        shot("search-11-big-results-lower")
        // (A row the swipe left half under the field is cut by the scroll's edge, not its layout.)
        let top = app.textFields["Search sessions, chats and code"].frame.maxY
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            if let frame = issue.element?.frame, frame.minY < top + 4 { return true }
            if issue.element?.elementType == .textField { return true }
            clipped.append("lower: \(issue.compactDescription): \(issue.element?.label ?? "?")")
            return true
        }
        XCTAssertEqual(clipped, [])
    }

    func testTheSearchsTargetsAreBigEnough() throws {
        launch("search", ["-EDENCODESearch", "passkey"])
        XCTAssertTrue(app.staticTexts["Symbols"].waitForExistence(timeout: 10))
        pause(1.5)
        var small: [String] = []
        try app.performAccessibilityAudit(for: .hitRegion) { issue in
            small.append("\(issue.compactDescription): \(issue.element?.label ?? "?") \(issue.element.map { "\($0.frame)" } ?? "")")
            return true
        }
        XCTAssertEqual(small, [])
    }
}
