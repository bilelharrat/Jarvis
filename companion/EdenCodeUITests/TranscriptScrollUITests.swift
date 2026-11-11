import XCTest

/// Reading a long session (the demo's session:99, 440 entries numbered in their words: the
/// iPhone opens on the newest 100 and loads older pages as the reader scrolls back).
final class TranscriptScrollUITests: EdenUITestCase {
    /// The entry numbers on screen now, between the header and the input bar ("Reply 429: …",
    /// "You: Message 430: …", "Done: Step 431: …"), from one snapshot of the screen.
    private func onScreen() throws -> [Int] {
        let snapshot = try app.snapshot()
        let screen = app.frame
        let pattern = try NSRegularExpression(pattern: "(?:Reply|Message|Step) ([0-9]+):")
        var found: [Int] = []
        func walk(_ node: XCUIElementSnapshot) {
            let label = node.label
            if !label.isEmpty, node.frame.minY > screen.minY + 150, node.frame.maxY < screen.maxY - 110,
               let match = pattern.firstMatch(in: label, range: NSRange(label.startIndex..., in: label)),
               let range = Range(match.range(at: 1), in: label), let number = Int(label[range]) {
                found.append(number)
            }
            node.children.forEach(walk)
        }
        walk(snapshot)
        return found
    }

    private func topOnScreen(file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        let numbers = try onScreen()
        let top = try XCTUnwrap(numbers.min(), "no entries on screen", file: file, line: line)
        return top
    }

    /// Flicking back through older pages: each flick moves about a screen, never a page more
    /// (it jumped about 100 entries when an older page came in during a flick, 2026-11-11).
    func testFlickingBackThroughOlderPagesNeverJumps() throws {
        launch("session:99")
        XCTAssertTrue(element("Reply 440").waitForExistence(timeout: 15))
        var top = try topOnScreen()
        var moves: [Int] = []
        for flick in 1...10 {
            app.swipeDown(velocity: .fast)
            pause(1.6)
            let now = try topOnScreen()
            moves.append(top - now)
            shot("readback-\(flick)")
            XCTAssertLessThan(top - now, 60, "flick \(flick) jumped from entry \(top) to \(now) (moves so far: \(moves))")
            XCTAssertGreaterThan(top - now, -5, "flick \(flick) went forward from \(top) to \(now)")
            top = now
        }
        XCTAssertLessThan(top, 300, "older pages came in (the first page starts at 341)")
    }

    /// The same, with older pages that take a relay's time to come (they land mid-flick).
    func testFlickingBackThroughSlowPagesNeverJumps() throws {
        launch("session:99", ["-EDENCODEPageDelay", "450"])
        XCTAssertTrue(element("Reply 440").waitForExistence(timeout: 15))
        var top = try topOnScreen()
        for flick in 1...9 {
            app.swipeDown(velocity: .fast)
            pause(1.0)
            shot("readback-slow-\(flick)")
            let now = try topOnScreen()
            XCTAssertLessThan(top - now, 60, "flick \(flick) jumped from entry \(top) to \(now)")
            XCTAssertGreaterThan(top - now, -5, "flick \(flick) went forward from \(top) to \(now)")
            top = now
        }
    }

    /// Reading back while a reply streams in: the words go on arriving below, and the screen
    /// stays where the reader is (it was pulled back to the bottom with every word).
    func testReadingBackWhileAReplyStreamsStaysPut() throws {
        launch("session:99", ["-EDENCODEStream", "YES"])
        XCTAssertTrue(element("word12").waitForExistence(timeout: 15), "no streamed words")
        app.swipeDown(velocity: .slow)
        pause(1.2)
        shot("stream-1-read-back")
        let top = try topOnScreen()
        XCTAssertLessThan(top, 430, "the reader scrolled up")
        pause(3)  // (36 more words)
        shot("stream-2-three-seconds-on")
        let later = try topOnScreen()
        XCTAssertEqual(later, top, "the screen moved while the reader read (from entry \(top) to \(later))")
    }

    /// At the bottom, the streamed words stay in sight as they come.
    func testAtTheBottomTheStreamedWordsStayInSight() throws {
        launch("session:99", ["-EDENCODEStream", "YES"])
        XCTAssertTrue(element("word12").waitForExistence(timeout: 15), "no streamed words")
        pause(3)
        let live = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "word")).firstMatch
        XCTAssertTrue(live.exists)
        let field = app.textFields["Message Eden Code"]
        XCTAssertLessThan(live.frame.maxY, field.frame.minY + 60, "the reply's end is above the input bar")
        XCTAssertGreaterThan(live.frame.maxY, app.frame.height * 0.45, "the reply's end is in sight")
        shot("stream-3-following")
    }
}
