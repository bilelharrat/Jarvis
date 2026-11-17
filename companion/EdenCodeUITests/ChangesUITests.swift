import XCTest

/// The Changes screens on the iPhone (the 2026-11-11 redesign, mockups 06-changes A; demo:
/// "Fix share-sheet crash" changed four files, +60 −6): the list of files under the receipt,
/// each file on its own screen with numbered lines, comments under their lines, Keep and
/// Undo, the next file a swipe away; Discard (it asks), Commit and Create PR on both. Back
/// to the session with the edge swipe every pushed iPhone screen has.
final class ChangesUITests: EdenUITestCase {
    private var header: XCUIElement { app.staticTexts["Changes"] }

    private func row(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(name) in ")).firstMatch
    }

    private func edgeSwipe() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.55))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.55)))
    }

    /// The file screen's title pill: the file's name (and what's left, in its own words).
    private func title(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "\(name),")).firstMatch
    }

    /// A file's screen: the scroller of its pages (the first scroll view there).
    private var pages: XCUIElement { app.scrollViews.firstMatch }

    /// A finger dragged across the pages, well inside them. (XCUIApplication's own swipes reach
    /// the screen's edges, where iOS takes them: one sent the app to the home screen.)
    private func swipePages(left: Bool) {
        let from = pages.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.85 : 0.15, dy: 0.45))
        let to = pages.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.15 : 0.85, dy: 0.45))
        from.press(forDuration: 0.02, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// A flick up through the file shown, above the bar.
    private func flickUp(_ velocity: XCUIGestureVelocity = .fast) {
        let from = pages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
        let to = pages.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.18))
        from.press(forDuration: 0.02, thenDragTo: to, withVelocity: velocity, thenHoldForDuration: 0)
    }

    func testAnEdgeSwipeGoesBackToTheSession() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(header.waitForExistence(timeout: 10))
        edgeSwipe()
        wait("the session to come back") { !self.header.exists }
        XCTAssertTrue(element("Running tests").waitForExistence(timeout: 5), "not back on the session")
        shot("changes-2-swiped-back")
    }

    /// 06-changes-a-1: the receipt with what the turn took, cost and ran on; four files, each
    /// with its folder, what's left and its +/−; what Discard would undo; the bar.
    func testTheListShowsEachFileWithWhatsLeftAndTheBar() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 10))
        XCTAssertEqual(row("share.js").label, "share.js in web/chat. 2 changes to review. 14 added, 3 removed.")
        XCTAssertEqual(row("ShareSheet.swift").label, "ShareSheet.swift in ios. Kept. 6 added, 1 removed.")
        XCTAssertEqual(row("upload.js").label, "upload.js in web/chat. 1 change to review. 9 added, 2 removed.")
        XCTAssertEqual(row("share.test.js").label, "share.test.js in web/chat/tests. New file · Kept. 31 added, 0 removed.")
        XCTAssertTrue(element("6 min · $0.38 · Opus 5.5").exists, "the receipt's time, cost and model")
        XCTAssertTrue(element("4 files").exists)
        XCTAssertTrue(app.staticTexts["Discard undoes the 3 changes you haven’t kept."].exists)
        for name in ["Discard", "Commit", "Create PR"] {
            XCTAssertTrue(app.buttons[name].exists, name)
            XCTAssertGreaterThanOrEqual(app.buttons[name].frame.height, 44, name)
        }
        XCTAssertGreaterThanOrEqual(row("share.js").frame.height, 44)
        shot("06-changes-a-1")
    }

    /// 06-changes-a-2: a file on its own screen, a comment under line 42, then the next file
    /// by the hint and by a swipe, and back to the list, which counts the comment.
    func testAFileOpensOnItsOwnScreenWithCommentsUnderTheirLines() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 10))
        row("share.js").tap()
        XCTAssertTrue(app.buttons["Back to the files"].waitForExistence(timeout: 5))
        XCTAssertTrue(title("share.js").exists)
        XCTAssertTrue(element("async function share(chat), line 39").exists, "the change's header")
        XCTAssertTrue(app.buttons["16 lines that didn’t change"].exists)
        XCTAssertTrue(app.buttons["Read this file aloud"].exists)
        XCTAssertTrue(app.buttons["Next file, ShareSheet.swift"].exists)
        // A tap on line 42 comments on it; the comment stays under the line.
        let line = app.buttons["Added 42: const url = img?.remoteUrl ?? img?.localFile;"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        line.tap()
        // (the sheet's field has the keyboard as it opens: a multi-line field, a text view)
        XCTAssertTrue(app.buttons["Send to session"].waitForExistence(timeout: 5))
        pause(0.8)
        app.typeText("Don’t fall back to the local file. If the upload fails, show an error.")
        app.buttons["Send to session"].tap()
        let bubble = element("Your comment: Don’t fall back to the local file.")
        XCTAssertTrue(bubble.waitForExistence(timeout: 5))
        wait("the comment to be sent") { self.element("Sent to the session").exists }
        XCTAssertGreaterThan(bubble.frame.minY, line.frame.minY, "under its line")
        pause(0.5)
        shot("06-changes-a-2")
        // The next file: by the hint, then by a swipe; and back by a swipe the other way. The
        // page settles where it belongs (its first line on the screen, under the finger's end).
        app.buttons["Next file, ShareSheet.swift"].tap()
        XCTAssertTrue(title("ShareSheet.swift").waitForExistence(timeout: 5))
        pause(0.6)
        swipePages(left: true)
        XCTAssertTrue(title("upload.js").waitForExistence(timeout: 5), "a swipe left didn't go to the next file")
        let upload = app.buttons["Line 18: export function upload(image) {"]
        wait("upload.js's page to settle on the screen") { upload.exists && upload.isHittable && abs(upload.frame.minX - 14) < 2 }
        shot("changes-3-upload-js")
        swipePages(left: false)
        XCTAssertTrue(title("ShareSheet.swift").waitForExistence(timeout: 5), "a swipe right didn't go back a file")
        // Back to the list: share.js counts its comment.
        app.buttons["Back to the files"].tap()
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 5))
        XCTAssertEqual(row("share.js").label, "share.js in web/chat. 2 changes to review · 1 comment. 14 added, 3 removed.")
        pause(0.5)
        shot("06-changes-a-1-moment")  // (the mockup's moment: one comment sent on share.js)
    }

    func testKeepAndUndoOnAFileAndKeptTappedAgain() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("upload.js").waitForExistence(timeout: 10))
        row("upload.js").tap()
        let keep = app.buttons["keep-h5"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        XCTAssertEqual(keep.label, "Keep")
        keep.tap()
        XCTAssertTrue(app.buttons["kept-h5"].waitForExistence(timeout: 5))
        XCTAssertTrue(title("upload.js").label.contains("Kept"), title("upload.js").label)
        app.buttons["Back to the files"].tap()
        XCTAssertTrue(row("upload.js").waitForExistence(timeout: 5))
        XCTAssertEqual(row("upload.js").label, "upload.js in web/chat. Kept. 9 added, 2 removed.")
        XCTAssertTrue(app.staticTexts["Discard undoes the 2 changes you haven’t kept."].exists)
        // Undo on share.js's first change: it goes from the file.
        row("share.js").tap()
        let undo = app.buttons["undo-h1"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertEqual(undo.label, "Undo")
        undo.tap()
        wait("the change to go") { !self.element("async function share(chat), line 39").exists }
        XCTAssertTrue(title("share.js").label.contains("1 change to review"), title("share.js").label)
    }

    /// A file's last change undone: the file goes, and the one that slid into its place shows
    /// (it used to jump back to the first file).
    func testWhenAFilesLastChangeIsUndoneTheNextFileShows() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("upload.js").waitForExistence(timeout: 10))
        row("upload.js").tap()
        let undo = app.buttons["undo-h5"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(title("share.test.js").waitForExistence(timeout: 5), "not on the file after upload.js")
        XCTAssertFalse(title("share.js").exists)
        XCTAssertFalse(title("upload.js").exists)
        // (its page is the one on the screen, not only its name in the title)
        let first = app.buttons["Added 1: import { share, canShare, shareLabel } from '../share.js';"]
        wait("share.test.js's page on the screen") { first.exists && first.isHittable }
    }

    /// Mark reviewed, at the end of a file: every change left in it is kept at once.
    func testMarkReviewedAtTheEndOfAFileKeepsWhatsLeft() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 10))
        row("share.js").tap()
        let mark = app.buttons["mark-reviewed:web/chat/share.js"]
        XCTAssertTrue(app.buttons["Back to the files"].waitForExistence(timeout: 5))
        var swipes = 0
        while !(mark.exists && mark.isHittable) && swipes < 8 {
            flickUp()
            swipes += 1
        }
        XCTAssertTrue(mark.isHittable, "Mark reviewed isn't at the file's end")
        XCTAssertEqual(mark.label, "Mark reviewed")
        shot("changes-7-mark-reviewed")
        mark.tap()
        wait("share.js to be kept") { self.title("share.js").label.contains("Kept") }
        XCTAssertFalse(mark.exists, "nothing left to mark")
        app.buttons["Back to the files"].tap()
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 5))
        XCTAssertEqual(row("share.js").label, "share.js in web/chat. Kept. 14 added, 3 removed.")
        XCTAssertTrue(app.staticTexts["Discard undoes the 1 change you haven’t kept."].exists)
    }

    /// Commit from a file's screen: every file leaves the view, so it goes back to the list,
    /// which says so (never further back, to the session).
    func testCommitFromAFileGoesBackToTheEmptyList() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 10))
        row("share.js").tap()
        XCTAssertTrue(app.buttons["Back to the files"].waitForExistence(timeout: 5))
        app.buttons["Commit"].tap()
        let write = app.buttons["Write it for me"]
        XCTAssertTrue(write.waitForExistence(timeout: 5))
        write.tap()
        let commit = app.buttons["commit-now"]
        wait("the written message") { commit.isEnabled }
        commit.tap()
        XCTAssertTrue(app.staticTexts["No changes in this view."].waitForExistence(timeout: 8))
        XCTAssertTrue(header.exists, "not on the Changes list")
        XCTAssertFalse(app.buttons["Back to the files"].exists)
    }

    func testDiscardAsksFirstAndUndoesOnlyWhatsNotKept() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("upload.js").waitForExistence(timeout: 10))
        app.buttons["Discard"].tap()
        let sure = app.buttons["Discard 3 changes"]
        XCTAssertTrue(sure.waitForExistence(timeout: 5), "Discard asks first")
        XCTAssertTrue(element("Undo every change in this view that you haven’t kept?").exists)
        shot("changes-4-discard-asks")
        sure.tap()
        wait("upload.js to go") { !self.row("upload.js").exists }
        XCTAssertTrue(row("ShareSheet.swift").exists, "a kept file stays")
        XCTAssertEqual(row("share.js").label, "share.js in web/chat. Kept. 9 added, 1 removed.")
        XCTAssertTrue(app.staticTexts["You’ve kept every change."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Discard"].isEnabled, "nothing left to discard")
    }

    func testCommitWritesAMessageAndCommitsTheSessionsChanges() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 10))
        app.buttons["Commit"].tap()
        let write = app.buttons["Write it for me"]
        XCTAssertTrue(write.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["The 3 changes you haven’t kept go in too."].exists)
        let commit = app.buttons["commit-now"]
        XCTAssertFalse(commit.isEnabled, "no message yet")
        write.tap()
        let field = app.textViews["Commit message"].exists ? app.textViews["Commit message"] : app.textFields["Commit message"]
        wait("the written message") { ((field.value as? String) ?? "").hasPrefix("Share a chat's photo") }
        shot("changes-5-commit")
        commit.tap()
        XCTAssertTrue(element("Committed 3f2a9c1: Share a chat's photo once its upload is done").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No changes in this view."].waitForExistence(timeout: 5))
        // Then Create PR: the branch's commits open one (it stayed off once nothing was left
        // uncommitted, so Commit, then Create PR, couldn't be done on the phone).
        XCTAssertFalse(app.buttons["Commit"].isEnabled, "nothing left to commit")
        let create = app.buttons["Create PR"]
        XCTAssertTrue(create.isEnabled, "Create PR after a commit")
        create.tap()
        XCTAssertTrue(element("Opened a draft pull request.").waitForExistence(timeout: 8))
    }

    func testCreatePROpensADraftPullRequest() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 10))
        app.buttons["Create PR"].tap()
        XCTAssertTrue(element("Opened a draft pull request.").waitForExistence(timeout: 5))
    }

    /// A big file (-EDENCODEBigDiff: 4,000 lines in 40 changes) reads to its end: its rows
    /// come lazily, a page at a time, as it's read down.
    func testABigFileReadsToItsEnd() throws {
        try phoneLayout()
        launch("changes:5", ["-EDENCODEBigDiff", "YES"])
        XCTAssertTrue(row("generated.js").waitForExistence(timeout: 10))
        row("generated.js").tap()
        XCTAssertTrue(element("export function block1(), line 1").waitForExistence(timeout: 5))
        // Its end: the 40th change's last line, then Mark reviewed (this file's). Hard flicks:
        // the file is some 77,000 points long.
        let last = app.buttons["Added 5950: rows.push({ block: 40, line: 100, text: 'generated line 100 of block 40' });"]
        let end = app.buttons["mark-reviewed:web/chat/generated.js"]
        var swipes = 0
        let start = Date()
        while !(last.exists && end.exists) && swipes < 60 {
            flickUp(XCUIGestureVelocity(rawValue: 6000))
            swipes += 1
        }
        XCTAssertTrue(last.exists, "the 40th change's last line never came after \(swipes) flicks")
        XCTAssertTrue(end.exists, "Mark reviewed, at the file's end")
        print(String(format: "EDENSPEED big-file swipes=%d in %.1f s", swipes, Date().timeIntervalSince(start)))
        shot("changes-6-big-file-end")
    }

    /// A fold opens: the unchanged lines between two changes, from the Mac.
    func testAFoldOpensTheUnchangedLines() throws {
        try phoneLayout()
        launch("changes:5")
        XCTAssertTrue(row("share.js").waitForExistence(timeout: 10))
        row("share.js").tap()
        let fold = app.buttons["16 lines that didn’t change"]
        XCTAssertTrue(fold.waitForExistence(timeout: 5))
        fold.tap()
        XCTAssertTrue(app.buttons["Line 46: function shareText(chat) {"].waitForExistence(timeout: 5))
        XCTAssertFalse(fold.exists)
    }
}
