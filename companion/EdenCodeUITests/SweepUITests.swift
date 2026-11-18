import XCTest

/// What the 2026-11-15 sweep fixed, as a hand finds it: a pairing link asks first, Settings
/// says which Mac is in use, and the phone's terminal asks before it ends the shell, its keys
/// full-size targets.
final class SweepUITests: EdenUITestCase {
    /// R2-22: an edencode://pair link (from a message, a web page) names the Mac and its address
    /// and waits for the owner's yes; Cancel pairs with nothing.
    func testAPairingLinkAsksBeforePairing() throws {
        launch()
        XCTAssertTrue(app.buttons["Exit demo"].waitForExistence(timeout: 10))
        let fp = String(repeating: "ab", count: 32)
        let link = try XCTUnwrap(URL(string: "edencode://pair?v=1&code=123456&host=attacker.example&port=443&fp=\(fp)&name=Studio"))
        XCUIDevice.shared.system.open(link)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let openIt = springboard.buttons["Open"]
        if openIt.waitForExistence(timeout: 3) { openIt.tap() }
        let alert = app.alerts["Pair with Studio?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "a pairing link paired without asking")
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "attacker.example")).firstMatch.exists,
                      "the question doesn't say where the code goes")
        XCTAssertFalse(element("Pairing with Studio").exists, "it began pairing before the owner said yes")
        shot("sweep-pair-link-asks")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertFalse(element("Pairing with Studio").exists)
    }

    /// The owner, 2026-11-17 ("the pair another Mac button doesn't even work"): from Settings (a sheet, as Usage
    /// is: the same PanelSheet) it opens pairing over the sheet; before, it tried to open it behind and nothing happened.
    func testPairAnotherMacOpensFromSettings() throws {
        for panel in ["settings"] {
            launch(panel)
            let pair = app.buttons["Pair another Mac"]
            XCTAssertTrue(pair.waitForExistence(timeout: 10), "no Pair another Mac in \(panel)")
            if !pair.isHittable { app.swipeUp() }
            pair.tap()
            let howTo = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "scan its code")).firstMatch
            XCTAssertTrue(howTo.waitForExistence(timeout: 5), "Pair another Mac did nothing in \(panel)")
            shot("pair-another-mac-\(panel)")
            app.terminate()
        }
    }

    /// R3-87: VoiceOver hears which Mac is in use (the row is selected, its value says so).
    func testSettingsSaysWhichMacIsInUse() throws {
        launch("settings")
        // (The Settings rows, "<Mac>, <address> · <fingerprint>": not the home's Mac line behind the sheet.)
        // (Not the iPad's sidebar either, beside the sheet: "Demo MacBook Air, …. Switch Mac".)
        let inUse = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT label ENDSWITH %@", "Demo MacBook Air,", "Switch Mac")).firstMatch
        XCTAssertTrue(inUse.waitForExistence(timeout: 10))
        XCTAssertTrue(inUse.isSelected, "the Mac in use isn't marked for VoiceOver")
        XCTAssertEqual(inUse.value as? String, "In use")
        let other = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Demo Mac Studio,")).firstMatch
        XCTAssertTrue(other.exists)
        XCTAssertFalse(other.isSelected)
    }

    /// R2-35, R2-43, R2-41: the ✕ asks before it ends the shell; it, Done and the key chips are
    /// 44 pt targets.
    func testClosingThePhonesShellAsksFirstAndItsKeysAreFullTargets() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("the iPad's terminal is its pane") }
        launch("terminal:11")
        let close = app.buttons["Close the terminal"]
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the terminal didn't open")
        XCTAssertTrue(element("demo@mac shop %").waitForExistence(timeout: 5), "no prompt from the Mac")
        for target in [close, app.buttons["Done"], app.buttons["Control C"], app.buttons["Escape"], app.buttons["Up arrow"]] {
            XCTAssertTrue(target.exists, target.debugDescription)
            XCTAssertGreaterThanOrEqual(target.frame.height, 44 - 0.34, "\(target.label) is under 44 pt")
        }
        close.tap()
        XCTAssertTrue(app.staticTexts["End the shell?"].waitForExistence(timeout: 5), "the ✕ ended the shell without asking")
        shot("sweep-terminal-close-asks")
        let cancel = app.buttons["Cancel"]
        if cancel.exists { cancel.tap() } else { app.tap() }
        XCTAssertTrue(app.textFields["Type a command"].waitForExistence(timeout: 5), "the terminal went though the owner kept it")
    }
}
