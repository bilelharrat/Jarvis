import XCTest

/// The iPhone's home (the redesign's 1 A and 9 B, 2026-11-11) on the demo: it opens on the list
/// of sessions, a row pushes its session and ‹ or the edge swipe brings the list back, a row
/// swiped left shows Stop and Archive, a new task is typed and started at the foot of the list
/// with its project chip, and Search covers the list. Pictures at the mockups' moments
/// (01-home-a, 01-home-a-2, 09-new-session-b-1/2/3) go to EDEN_SHOTS.
final class HomeUITests: EdenUITestCase {
    /// A row on the list: its VoiceOver words start with the session's name.
    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch
    }

    /// The session's title pill: its words start with the name and a full stop.
    private func titlePill(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ".")).firstMatch
    }

    private var taskField: XCUIElement { app.textFields["New task"] }

    func testTheAppOpensOnItsListOfSessions() throws {
        try phoneLayout()
        launch()
        XCTAssertTrue(row("Passkey sign-in").waitForExistence(timeout: 10), "the app didn't open on its list")
        for title in ["Sessions", "Needs you", "Working", "Recent"] {
            XCTAssertTrue(shows(app.staticTexts[title]), "no \(title)")
        }
        XCTAssertTrue(row("Passkey sign-in").label.contains("Can I add the passkeys table?"), row("Passkey sign-in").label)
        XCTAssertTrue(row("Fix share-sheet crash").label.contains("Running tests · 3 of 41"), row("Fix share-sheet crash").label)
        XCTAssertTrue(row("VoiceOver labels").label.contains("Editing SettingsView.swift"))
        // "Done · ready to review" is for one done today; the demo's ended 25 min ago, which
        // just after midnight was yesterday ("Done"): the run at 00:22 on 2026-11-12 failed here.
        let chat = row("Chat list redesign").label
        let ended = Date().addingTimeInterval(-25 * 60)
        if Calendar.current.isDateInToday(ended.addingTimeInterval(-120)) {
            XCTAssertTrue(chat.contains("Done · ready to review"), chat)
        } else if !Calendar.current.isDateInToday(ended.addingTimeInterval(120)) {
            XCTAssertTrue(chat.contains("Done") && !chat.contains("ready to review"), chat)
        } else {
            XCTAssertTrue(chat.contains("Done"), chat)
        }
        for button in ["Inbox, 2", "Queue, 2", "Settings", "Search sessions, chats and code"] {
            XCTAssertTrue(shows(app.buttons[button]), "no \(button)")
        }
        XCTAssertTrue(shows(element("Connected to Demo MacBook Air through the relay")), "no Mac line")
        XCTAssertTrue(shows(taskField), "no new-session bar")
        XCTAssertTrue(shows(element("Project: askeden")), "the chip isn't on the project used last")
        XCTAssertTrue(shows(element("Model, effort and mode: Opus 5.5, Medium effort")))
        XCTAssertFalse(titlePill("Passkey sign-in").exists, "a session opened by itself")
        // Where 01-home-a puts them: "Sessions" just under the header, 4 pt in from the groups'
        // edge, and the search field as wide as the groups. (Measured once the list is still.)
        let title = app.staticTexts["Sessions"]
        settle(title)
        let group = row("Passkey sign-in").frame
        let search = app.buttons["Search sessions, chats and code"].frame
        let mic = app.buttons["Search by voice"].frame
        XCTAssertLessThan(title.frame.minY - app.buttons["Settings"].frame.maxY, 14, "a gap over \"Sessions\"")
        XCTAssertEqual(title.frame.minX, group.minX + 4, accuracy: 2, "\"Sessions\" isn't in line with the groups")
        XCTAssertEqual(search.minX, group.minX, accuracy: 1, "the search field is narrower than the groups")
        XCTAssertEqual(mic.maxX, group.maxX, accuracy: 1, "the search field is narrower than the groups")
        pause(1)
        shot("home-01-list")
    }

    func testARowPushesItsSessionAndBackComesHome() throws {
        try phoneLayout()
        launch()
        XCTAssertTrue(row("Fix share-sheet crash").waitForExistence(timeout: 10))
        row("Fix share-sheet crash").tap()
        XCTAssertTrue(titlePill("Fix share-sheet crash").waitForExistence(timeout: 5), "the row didn't push its session")
        let back = app.buttons["Sessions, 1 needs you"]
        XCTAssertTrue(back.exists, "no back button with the count of the others that need you")
        // ‹ and the count side by side (01-home-a-2: 63 pt), not squeezed by the title pill.
        XCTAssertGreaterThanOrEqual(back.frame.width, 58, "the back button is squeezed: its count sits on the ‹")
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 5))
        pause(1)
        shot("home-02-session")
        back.tap()
        XCTAssertTrue(row("Fix share-sheet crash").waitForExistence(timeout: 5), "back didn't bring the list")
        wait("the session to go") { !self.titlePill("Fix share-sheet crash").exists }
    }

    func testTheEdgeSwipeGoesBackToTheList() throws {
        try phoneLayout()
        launch()
        XCTAssertTrue(row("Chat list redesign").waitForExistence(timeout: 10))
        row("Chat list redesign").tap()
        XCTAssertTrue(titlePill("Chat list redesign").waitForExistence(timeout: 5))
        pause(0.8)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)))
        wait("the edge swipe to go back") { !self.titlePill("Chat list redesign").exists }
        XCTAssertTrue(row("Chat list redesign").waitForExistence(timeout: 5))
    }

    func testASwipeLeftShowsStopAndArchive() throws {
        try phoneLayout()
        launch()
        let voice = row("VoiceOver labels")
        XCTAssertTrue(voice.waitForExistence(timeout: 10))
        voice.swipeLeft()
        XCTAssertTrue(app.buttons["Archive"].waitForExistence(timeout: 5), "no Archive")
        XCTAssertTrue(app.buttons["Stop"].exists, "no Stop on a working row")
        pause(0.6)
        shot("home-03-swiped")
        XCTAssertFalse(titlePill("VoiceOver labels").exists, "the swipe opened its session")
        app.buttons["Archive"].tap()
        wait("the archived row to go") { !self.row("VoiceOver labels").exists }
        XCTAssertFalse(titlePill("VoiceOver labels").exists)
        // A row at rest has nothing to stop: Archive alone.
        row("Chat list redesign").swipeLeft()
        XCTAssertTrue(app.buttons["Archive"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Stop"].exists, "Stop on a session at rest")
        // One that waits on the owner stays until it's answered: Stop alone.
        row("Passkey sign-in").swipeLeft()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Archive"].exists, "Archive on a session that waits on you")
    }

    func testStopFromTheListEndsItsTurn() throws {
        launch()
        let share = row("Fix share-sheet crash")
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        share.swipeLeft()
        XCTAssertTrue(app.buttons["Stop"].waitForExistence(timeout: 5))
        app.buttons["Stop"].tap()
        wait("it to rest as done") { self.row("Fix share-sheet crash").label.contains("Done") }
    }

    func testANewTaskStartsFromTheList() throws {
        try phoneLayout()
        launch()
        XCTAssertTrue(taskField.waitForExistence(timeout: 10))
        pause(0.8)
        shot("home-04-bar")  // 09-new-session-b-1
        taskField.tap()
        wait("the keyboard for the new task") { self.app.keyboards.firstMatch.exists }
        taskField.typeText("Settings opens slowly on the Mac. Find out why.")
        let start = app.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5), "no Start once there's a task")
        // The project chip's menu, the keyboard up (09-new-session-b-2).
        let chip = element("Project: askeden")
        XCTAssertTrue(shows(chip), "no project chip")
        chip.tap()
        let third = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "model router")).firstMatch
        XCTAssertTrue(third.waitForExistence(timeout: 5), "the chip's menu doesn't list the projects used last")
        // Each with its branch and what runs in it, the one used last first, at the top.
        XCTAssertTrue(shows(element("main · 2 working")), "the projects' second lines")
        XCTAssertTrue(shows(element("All projects")), "no All projects…")
        XCTAssertTrue(shows(element("Work in an isolated copy")))
        // (Where they sit, once the menu has finished opening.)
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "askeden")).firstMatch
        settle(third)
        XCTAssertLessThan(first.frame.minY, third.frame.minY, "Recent isn't in the order used")
        XCTAssertLessThan(third.frame.maxY, element("All projects").frame.minY, "Recent isn't above All projects…")
        shot("home-05-project-menu")
        third.tap()
        XCTAssertTrue(element("Project: model router").waitForExistence(timeout: 5), "the chip didn't take the project")
        start.tap()
        let made = row("Settings opens slowly on the Mac. Find out why.")
        XCTAssertTrue(made.waitForExistence(timeout: 10), "the new session isn't on the list")
        wait("the new row to say it's starting in model router") {
            made.label.contains("Starting") && made.label.contains("model router")
        }
        XCTAssertTrue(element("Project: model router").exists, "the chip lost its project")
        // (The row comes with the list's refresh; the box empties just after.)
        wait("the bar to let the task go") { !start.exists }
        XCTAssertFalse(titlePill("Settings opens slowly").exists, "Start left the list")
        // It sits at the top of Working, above the two that were working.
        wait("the new row at the top of Working") { made.frame.minY < self.row("Fix share-sheet crash").frame.minY }
        pause(0.6)
        shot("home-06-started")  // 09-new-session-b-3
    }

    /// Waits until the element stops moving (a list or a menu coming in), to measure it.
    private func settle(_ element: XCUIElement) {
        var last = element.frame
        wait("the screen to stop moving") {
            self.pause(0.3)
            let now = element.frame
            defer { last = now }
            return now == last
        }
    }

    func testTheStartersSitUnderTheEmptyBox() throws {
        try phoneLayout()
        launch()
        XCTAssertTrue(taskField.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Fix a bug. Exterminator Mode"].exists, "the starters show at rest")
        taskField.tap()
        let fix = app.buttons["Fix a bug. Exterminator Mode"]
        XCTAssertTrue(fix.waitForExistence(timeout: 5), "no starters under the empty box")
        XCTAssertTrue(app.buttons["Explain the project. Where things live"].exists)
        XCTAssertTrue(app.buttons["Review changes. Before you push"].exists)
        pause(0.5)
        shot("home-07-starters")
        fix.tap()
        wait("the starter's words in the box") { (self.taskField.value as? String)?.hasPrefix("Find and fix this bug") ?? false }
        XCTAssertFalse(fix.exists, "the starters stayed over a task")
    }

    func testThePencilInASessionGoesBackToTheBar() throws {
        try phoneLayout()
        launch("session:5")
        let pencil = app.buttons["New session"]
        XCTAssertTrue(pencil.waitForExistence(timeout: 10))
        pencil.tap()
        XCTAssertTrue(row("Fix share-sheet crash").waitForExistence(timeout: 5), "✎ didn't go back to the list")
        wait("the keyboard for the new task") { self.app.keyboards.firstMatch.exists }
        taskField.typeText("x")
        XCTAssertEqual(taskField.value as? String, "x", "the keyboard wasn't the new task's")
    }

    func testSearchCoversTheListAndOpensWhatItFinds() throws {
        try phoneLayout()
        launch()
        let open = app.buttons["Search sessions, chats and code"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        let field = app.textFields["Search sessions, chats and code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no search field")
        field.tap()
        field.typeText("share")
        let found = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Session: Fix share-sheet crash")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 10), "the search found nothing")
        shot("home-08-search")
        found.tap()
        XCTAssertTrue(titlePill("Fix share-sheet crash").waitForExistence(timeout: 5), "the result didn't open")
        XCTAssertFalse(field.exists, "the search stayed over the session")
        // Back on the list, the search is shut.
        app.buttons["Sessions, 1 needs you"].tap()
        XCTAssertTrue(row("Passkey sign-in").waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["Search sessions, chats and code"].exists)
    }

    // (Dark: XCUIDevice's appearance didn't reach the app on the iOS 27 simulator, its pictures
    // came out light; the run's script takes them with `simctl ui appearance dark` instead.)

    /// At the largest text size (the app stops at AX3) the rows wrap rather than cut words, and
    /// every control is a 44 pt target.
    func testTheLargestTextSizeCutsNoWords() throws {
        try phoneLayout()
        launch(nil, ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(row("Passkey sign-in").waitForExistence(timeout: 10))
        pause(1.5)
        shot("home-11-big")
        // "Sessions" stays one word on one line (it broke into "Sessio" and "ns").
        let title = app.staticTexts["Sessions"].frame
        XCTAssertLessThan(title.height, title.width * 0.5, "\"Sessions\" broke onto two lines")
        var clipped: [String] = []
        try app.performAccessibilityAudit(for: .textClipped) { issue in
            clipped.append("\(issue.compactDescription): \(issue.element?.label ?? "?")")
            return true
        }
        XCTAssertEqual(clipped, [])
    }

    func testTheListsTargetsAreBigEnough() throws {
        launch()
        XCTAssertTrue(row("Passkey sign-in").waitForExistence(timeout: 10))
        pause(1.5)
        var small: [String] = []
        try app.performAccessibilityAudit(for: .hitRegion) { issue in
            small.append("\(issue.compactDescription): \(issue.element?.label ?? "?") \(issue.element.map { "\($0.frame)" } ?? "")")
            return true
        }
        XCTAssertEqual(small, [])
    }
}
