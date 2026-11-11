import UIKit
import XCTest

/// The iPad at full width keeps its Changes as it was (the 2026-11-11 iPhone redesign is
/// compact width only): the stack of file cards with Keep, Undo and a comment button on each
/// change, Undo all and Open pull request at the bottom; no list of files, no Discard bar.
/// Runs on an iPad simulator; skipped on an iPhone.
final class IPadChangesUITests: EdenUITestCase {
    func testTheIPadKeepsItsStackOfCards() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("the iPad's own layout") }
        XCUIDevice.shared.orientation = .landscapeLeft
        launch("pane:5:changes")
        XCTAssertTrue(app.buttons["Open pull request"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Undo all"].exists)
        XCTAssertTrue(app.buttons["Comment on this change"].firstMatch.exists, "each change's comment button")
        XCTAssertFalse(app.buttons["Discard"].exists, "the iPhone's bar")
        XCTAssertFalse(app.buttons["Create PR"].exists, "the iPhone's bar")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'share.js in '")).firstMatch.exists, "the iPhone's list")
        shot("ipad-changes-unchanged")
    }
}
