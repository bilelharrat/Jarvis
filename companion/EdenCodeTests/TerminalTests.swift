import SwiftUI
import XCTest
@testable import EdenCode

/// The terminal (the 2026-11-15 sweep): one shell however many ask for it, sizes that land,
/// keystrokes in order, the last lines sent only once and said when they didn't go, a shell that
/// ended or couldn't be read started again, and the Mac's bytes read whole however its reads
/// are cut. The Mac is the test Recorder.
@MainActor
final class TerminalTests: XCTestCase {
    private func until(_ what: String, timeout: Double = 5, _ done: () -> Bool) async throws {
        let end = Date().addingTimeInterval(timeout)
        while !done() && Date() < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done(), what)
    }

    private func chunk(_ text: String, dropped: Bool = false, exited: Bool = false) -> PhoneTermChunk {
        PhoneTermChunk(data: Data(text.utf8).base64EncodedString(), next: 0, dropped: dropped, exited: exited)
    }

    private func shell(_ mac: Recorder, phone: Bool = true) -> TerminalSession {
        let shell = TerminalSession(sessionID: 5, phone: phone, backend: mac)
        shell.settle = .milliseconds(60)
        shell.pause = { _ in }
        return shell
    }

    // MARK: - Opening (R2-25, R2-29)

    /// The unlock and the console's own start, at the same time, open one shell.
    func testTwoStartsOpenOneShell() async {
        let mac = Recorder()
        let shell = shell(mac)
        async let first: Void = shell.start()
        async let second: Void = shell.start()
        _ = await (first, second)
        let opens = await mac.termOpens
        XCTAssertEqual(opens, 1, "two shells opened on the Mac")
        XCTAssertEqual(shell.term, "t1")
        shell.stopReading()
    }

    /// A command typed while the shell opens isn't taken (and so isn't cleared from the line).
    func testTypingBeforeTheShellOpensIsNotTaken() async {
        let mac = Recorder()
        let shell = shell(mac)
        XCTAssertFalse(shell.send("ls\r"))
        await shell.start()
        XCTAssertTrue(shell.send("ls\r"))
        shell.stopReading()
    }

    // MARK: - Sizing (R2-26, R2-27)

    /// Turned to landscape and back within the settle time: the portrait size the Mac has stays.
    func testASizeBackToTheOneSentDropsTheOneWaiting() async throws {
        let mac = Recorder()
        let shell = shell(mac)
        await shell.start()
        let portrait = CGSize(width: 393, height: 600), landscape = CGSize(width: 852, height: 300)
        shell.fit(portrait, size: Term.phoneSize)
        try await until("the portrait size") { shell.sentGrid.count == 2 }
        let sent = await mac.resizes
        XCTAssertEqual(sent.count, 1)
        shell.fit(landscape, size: Term.phoneSize)
        shell.fit(portrait, size: Term.phoneSize)
        try await Task.sleep(for: .milliseconds(200))
        let after = await mac.resizes
        XCTAssertEqual(after, sent, "the landscape size went after the phone was back in portrait")
        shell.stopReading()
    }

    /// A size the Mac didn't take is sent again by the next fit.
    func testASizeThatDidntGoIsSentAgain() async throws {
        let mac = Recorder()
        let shell = shell(mac)
        await shell.start()
        await mac.fail("resize", with: JarvisError.connectionLost)
        let portrait = CGSize(width: 393, height: 600)
        shell.fit(portrait, size: Term.phoneSize)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(shell.sentGrid, [])
        await mac.fail("resize", with: nil)
        shell.fit(portrait, size: Term.phoneSize)
        try await until("sent again") { !shell.sentGrid.isEmpty }
        let sent = await mac.resizes
        XCTAssertEqual(sent.count, 1)
        shell.stopReading()
    }

    // MARK: - To the session (R2-28)

    /// Offline, the last lines don't go and it says so; a double tap sends them once.
    func testTheLastLinesSayWhenTheyDidntGoAndGoOnce() async throws {
        let mac = Recorder()
        await mac.scriptTerm([chunk("build failed\r\n$ ")])
        let shell = shell(mac)
        await shell.start()
        try await until("the output") { shell.screen.text.contains("build failed") }
        await mac.fail("send", with: JarvisError.unreachable("offline"))
        let failed = await shell.sendToSession()
        XCTAssertFalse(failed)
        XCTAssertNotNil(shell.sendProblem)
        await mac.fail("send", with: nil)
        async let one = shell.sendToSession()
        async let two = shell.sendToSession()
        let results = await [one, two]
        XCTAssertEqual(results.filter { $0 }.count, 1)
        let sends = await mac.calls.filter { $0.hasPrefix("send 5") }
        XCTAssertEqual(sends.count, 1, "the lines went twice")
        XCTAssertNil(shell.sendProblem)
        shell.stopReading()
    }

    // MARK: - Typing (R2-36, R2-37)

    /// Ctrl-C, then a command: they reach the shell in that order, even when the first is slow.
    func testKeystrokesReachTheShellInOrder() async throws {
        let mac = Recorder()
        await mac.slowWrite("\u{3}", .milliseconds(80))
        let shell = shell(mac)
        await shell.start()
        XCTAssertTrue(shell.send("\u{3}"))
        XCTAssertTrue(shell.send("ls\r"))
        for _ in 0..<50 {
            let writes = await mac.calls.filter { $0.hasPrefix("term write") }
            if writes.count == 2 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let writes = await mac.calls.filter { $0.hasPrefix("term write") }
        XCTAssertEqual(writes, ["term write \u{3}", "term write ls\r"])
        // One that fails says so.
        await mac.fail("write", with: JarvisError.connectionLost)
        shell.send("pwd\r")
        try await until("the failure said") { shell.sendProblem != nil }
        shell.stopReading()
    }

    /// A hardware keyboard's Ctrl-letters, Esc, Tab and arrows send the shell's bytes.
    func testHardwareKeysSendTheShellsBytes() {
        func bytes(_ key: KeyEquivalent, _ chars: String = "", _ mods: EventModifiers = []) -> String? {
            TerminalSession.bytes(for: key, characters: chars, modifiers: mods)
        }
        XCTAssertEqual(bytes(KeyEquivalent("c"), "c", .control), "\u{3}")
        XCTAssertEqual(bytes(KeyEquivalent("d"), "d", .control), "\u{4}")
        XCTAssertEqual(bytes(KeyEquivalent("l"), "l", .control), "\u{C}")
        XCTAssertEqual(bytes(.escape), "\u{1B}")
        XCTAssertEqual(bytes(.tab), "\t")
        XCTAssertEqual(bytes(.upArrow), "\u{1B}[A")
        XCTAssertEqual(bytes(.downArrow), "\u{1B}[B")
        XCTAssertEqual(bytes(.leftArrow), "\u{1B}[D")
        XCTAssertEqual(bytes(.rightArrow), "\u{1B}[C")
        XCTAssertNil(bytes(KeyEquivalent("c"), "c"))  // (plain letters: the field types them)
    }

    // MARK: - The shell's end and failures (R2-34, R2-38, R2-68)

    /// exit: nothing more is typed into the dead shell, and a new one starts.
    func testAnEndedShellTakesNoTypingAndANewOneStarts() async throws {
        let mac = Recorder()
        await mac.scriptTerm([chunk("logout\r\n", exited: true)])
        let shell = shell(mac)
        await shell.start()
        try await until("the shell ended") { shell.exited }
        XCTAssertFalse(shell.ready)
        XCTAssertFalse(shell.send("ls\r"), "typing went to the dead shell")
        await shell.restart()
        XCTAssertFalse(shell.exited)
        XCTAssertTrue(shell.ready)
        let opens = await mac.termOpens
        XCTAssertEqual(opens, 2)
        shell.stopReading()
    }

    /// The Mac dropped output it couldn't keep: the screen says so where it happened.
    func testDroppedOutputIsMarked() async throws {
        let mac = Recorder()
        await mac.scriptTerm([chunk("one\r\n", dropped: true)])
        let shell = shell(mac)
        await shell.start()
        try await until("the mark") { shell.screen.text.contains("[…earlier output dropped…]") }
        XCTAssertTrue(shell.screen.text.hasSuffix("one\n"))
        shell.stopReading()
    }

    /// Reads that keep failing say why, and Try Again opens a shell again.
    func testRepeatedReadFailuresCanBeTriedAgain() async throws {
        let mac = Recorder()
        await mac.fail("read", with: JarvisError.unreachable("asleep"))
        let shell = shell(mac)
        await shell.start()
        try await until("the problem") { shell.problem != nil }
        await mac.fail("read", with: nil)
        await shell.restart()
        XCTAssertNil(shell.problem)
        XCTAssertTrue(shell.ready)
        shell.stopReading()
    }

    // MARK: - The Mac's bytes (R2-30, R2-31, R2-32, R2-39)

    /// A carriage return at the end of one read starts the line over for the next.
    func testACarriageReturnCarriesIntoTheNextChunk() {
        var t = TerminalText()
        t.add("Downloading 10%\r")
        t.add("Downloading 20%")
        XCTAssertEqual(t.text, "Downloading 20%")
        t.add("\r")
        t.add("\n$ ")
        XCTAssertEqual(t.text, "Downloading 20%\n$ ")
    }

    /// A character cut between two reads (the ❯ prompt: E2 9D AF) comes through whole.
    func testACharacterCutBetweenReadsComesThroughWhole() {
        var t = TerminalText()
        let bytes = Data("ok ❯ ".utf8)
        let cut = bytes.firstIndex(of: 0x9D)!
        t.add(bytes: bytes[..<cut])
        t.add(bytes: bytes[cut...])
        XCTAssertEqual(t.text, "ok ❯ ")
        XCTAssertFalse(t.text.contains("\u{FFFD}"))
        XCTAssertEqual(TerminalText.incompleteTail(Data([0x61, 0xF0, 0x9F])), 2)
        XCTAssertEqual(TerminalText.incompleteTail(Data("ok".utf8)), 0)
    }

    /// An escape sequence cut between reads prints none of itself.
    func testAnEscapeCutBetweenReadsPrintsNothing() {
        var t = TerminalText()
        t.add("\u{1B}[1;3")
        t.add("2mdemo\u{1B}[0m\r\n")
        XCTAssertEqual(t.text, "demo\n")
        t.add("\u{1B}]0;tit")
        t.add("le\u{7}$ ")
        XCTAssertEqual(t.text, "demo\n$ ")
        t.add("\u{1B}")
        t.add("[Kx")
        XCTAssertEqual(t.text, "demo\n$ x")
    }

    /// New output splits only the last block's lines again (not the whole text), and the blocks
    /// are the same as splitting it all, through old lines going off the front too.
    func testNewOutputSplitsOnlyTheLastBlock() {
        var t = TerminalText(limit: 50_000)
        t.add((1...5_000).map { "line \($0)" }.joined(separator: "\n") + "\n$ ")
        t.add("ls\r\n")
        XCTAssertLessThanOrEqual(t.lastSplitLines, TerminalText.blockLines + 1, "the whole text was split again")
        XCTAssertEqual(t.blocks, TerminalText.blocks(of: t.text, firstLine: t.droppedLines))
        var capped = TerminalText(limit: 3_000)
        for n in 1...400 {
            capped.add("row \(n)\(n % 3 == 0 ? "\r" : "")\n")
            if n % 7 == 0 { capped.add("x\u{8}y") }
            XCTAssertEqual(capped.blocks, TerminalText.blocks(of: capped.text, firstLine: capped.droppedLines), "after row \(n)")
        }
        XCTAssertEqual(capped.blocks.map(\.text).joined(separator: "\n"), capped.earlier)
    }

    // MARK: - The pane's words and sizes (R2-33, R2-40, R2-42, R2-44)

    func testEveryKeyHasASpokenName() {
        for key in TerminalPane.touchKeys {
            XCTAssertFalse(key.spoken.contains { "⌃↑↓←→".contains($0) }, key.spoken)
            XCTAssertFalse(key.spoken.isEmpty)
        }
        XCTAssertEqual(Set(TerminalPane.touchKeys.map(\.spoken)).count, TerminalPane.touchKeys.count)
    }

    /// Face ID falls back to the passcode (.deviceOwnerAuthentication); a phone with no passcode
    /// at all is read as such, and Settings asks for one there (R2-62).
    func testAPhoneWithNoPasscodeIsSaidInSettings() {
        XCTAssertEqual(OwnerCheck.lock(canEvaluate: true, error: nil), .ask)
        XCTAssertEqual(OwnerCheck.lock(canEvaluate: false, error: .passcodeNotSet), .noPasscode)
        XCTAssertEqual(OwnerCheck.lock(canEvaluate: false, error: .notInteractive), .unavailable)
        XCTAssertEqual(OwnerCheck.lock(canEvaluate: false, error: .invalidContext), .unavailable)
        XCTAssertEqual(OwnerCheck.lock(canEvaluate: false, error: nil), .unavailable)
        XCTAssertEqual(OwnerCheck.passcodeNote(.noPasscode, device: "iPhone"),
                       "Set a passcode on this iPhone to use the terminal and approvals that need Face ID. Until then they stay locked.")
        XCTAssertNil(OwnerCheck.passcodeNote(.ask, device: "iPhone"))
        XCTAssertNil(OwnerCheck.passcodeNote(.unavailable, device: "iPhone"))
    }

    /// The check fails closed (Exterminator 57142e6a, R2-62): a phone with no passcode (so no
    /// Face ID either) has nothing to check the owner with, so the terminal doesn't open, and
    /// its lock says why instead of offering an unlock that can't happen. Only Face ID or the
    /// passcode saying yes opens it.
    func testAPhoneWithNoPasscodeKeepsTheTerminalLocked() async {
        let asked = Box(false)
        let opened = await OwnerCheck.confirm("Open your Mac’s terminal for this session", lock: .noPasscode) { _ in
            asked.value = true
            return true
        }
        XCTAssertFalse(opened, "the terminal opened on a phone with no passcode, unchecked")
        XCTAssertFalse(asked.value)
        let unavailable = await OwnerCheck.confirm("x", lock: .unavailable) { _ in true }
        let yes = await OwnerCheck.confirm("x", lock: .ask) { _ in true }
        let no = await OwnerCheck.confirm("x", lock: .ask) { _ in false }
        XCTAssertFalse(unavailable)
        XCTAssertTrue(yes)
        XCTAssertFalse(no)
        XCTAssertEqual(TerminalPane.lockedWords(.noPasscode, device: "iPhone"),
                       "This iPhone has no passcode, so nothing can check it’s you. Set one in Settings › Face ID & Passcode to unlock the terminal.")
        XCTAssertNil(TerminalPane.lockedWords(.ask, device: "iPhone"))
        XCTAssertNil(TerminalPane.lockedWords(.unavailable, device: "iPhone"))
    }

    private final class Box<T>: @unchecked Sendable {
        var value: T
        init(_ value: T) { self.value = value }
    }

    func testTheUnlockSaysTheCheckThisPhoneDoes() {
        XCTAssertEqual(TerminalPane.unlockTitle(.faceID), "Unlock with Face ID")
        XCTAssertEqual(TerminalPane.unlockTitle(.touchID), "Unlock with Touch ID")
        XCTAssertEqual(TerminalPane.unlockTitle(.passcode), "Unlock with Passcode")
        XCTAssertEqual(TerminalPane.unlockSymbol(.touchID), "touchid")
    }

    /// The terminal's text grows with Dynamic Type, up to its own cap (AX3: the rest of the
    /// app goes on to AX5).
    func testTheTerminalTextGrowsWithDynamicType() {
        let big = UIFontMetrics(forTextStyle: .body).scaledValue(for: Term.phoneSize, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityLarge))
        XCTAssertGreaterThan(Term.capped(big, base: Term.phoneSize), Term.phoneSize)
        let huge = UIFontMetrics(forTextStyle: .body).scaledValue(for: Term.phoneSize, compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge))
        XCTAssertEqual(Term.capped(huge, base: Term.phoneSize), EdenType.scaled(Term.phoneSize, at: Term.largest), accuracy: 0.01)
        XCTAssertLessThan(Term.grid(CGSize(width: 369, height: 600), size: big).cols,
                          Term.grid(CGSize(width: 369, height: 600), size: Term.phoneSize).cols)
    }

    /// Scrolled up to read, new output leaves it there; at the end, it follows.
    func testNewOutputFollowsOnlyFromTheEnd() {
        XCTAssertTrue(Term.atEnd(offset: 400, visible: 600, content: 1_000))
        XCTAssertTrue(Term.atEnd(offset: 390, visible: 600, content: 1_000))
        XCTAssertFalse(Term.atEnd(offset: 100, visible: 600, content: 1_000))
    }

    // MARK: - Artifacts (R3-78)

    /// Only the artifact's own page shows in its pane: a page its script goes to opens in
    /// Safari, and other apps' schemes go nowhere.
    func testAnArtifactsPageCantGoElsewhereInsideTheApp() {
        XCTAssertEqual(ArtifactWebView.policy(for: URL(string: "about:blank"), mainFrame: true), .allow)
        let login = URL(string: "https://evil.example/login")!
        XCTAssertEqual(ArtifactWebView.policy(for: login, mainFrame: true), .safari(login))
        XCTAssertEqual(ArtifactWebView.policy(for: URL(string: "shortcuts://run-shortcut?name=x"), mainFrame: true), .cancel)
        XCTAssertEqual(ArtifactWebView.policy(for: URL(string: "data:text/html,hi"), mainFrame: true), .cancel)
        XCTAssertEqual(ArtifactWebView.policy(for: URL(string: "https://cdn.example/frame"), mainFrame: false), .allow)
    }
}
