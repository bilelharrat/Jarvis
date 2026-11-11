import SwiftUI
import UIKit
import XCTest
@testable import EdenCode

/// The iPhone's session read as a chat (redesign item 3 A, 2026-11-11): each turn is the
/// owner's words, one line for its work (its steps and the replies between them folded into
/// it), the reply, a chip for its files and its receipt as one quiet line.
@MainActor
final class SessionChatTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    private func kinds(_ rows: [ChatRow]) -> [String] {
        rows.map { row in
            switch row.kind {
            case .user: "user"
            case .work(let w): w.live ? "live" : "work \(w.steps)"
            case .reply: "reply"
            case .note: "note"
            case .artifact: "artifact"
            case .receipt: "receipt"
            }
        }
    }

    private func work(_ rows: [ChatRow], _ n: Int = 0) throws -> TurnWork {
        let found = rows.compactMap { row -> TurnWork? in if case .work(let w) = row.kind { w } else { nil } }
        return try XCTUnwrap(found.dropFirst(n).first)
    }

    private func receipt(_ rows: [ChatRow], _ n: Int = 0) throws -> TurnReceipt {
        let found = rows.compactMap { row -> TurnReceipt? in if case .receipt(let r) = row.kind { r } else { nil } }
        return try XCTUnwrap(found.dropFirst(n).first)
    }

    // MARK: - Turns

    /// The mockup's session (03-session-a): two turns, each four short pieces.
    func testEachTurnIsItsWordsOneWorkLineTheReplyAndItsReceipt() throws {
        let now = Date()
        let rows = SessionModel.chat(DemoBackend.restartTranscript(now: now), receipts: DemoBackend.restartReceipts, working: false)
        XCTAssertEqual(kinds(rows), ["user", "work 12", "reply", "receipt", "user", "work 3", "reply", "receipt"])
        XCTAssertEqual(rows.map(\.id), ["u1", "w1", "r14", "c15", "u16", "w16", "r20", "c21"])
        // The mockup's spaces: none above the first, 14 under the owner's words, the work line's
        // own below it, 8 from the reply to its chip, 26 above the next turn.
        XCTAssertEqual(rows.map(\.top), [0, 14, 0, 8, 26, 14, 0, 8])
        let first = try work(rows)
        XCTAssertEqual(first.steps, 12)
        XCTAssertEqual(first.failed, 0, "the failed run was put right by the next")
        XCTAssertEqual(first.seconds.map(TurnTime.text), "9 min")
        XCTAssertEqual(try work(rows, 1).seconds.map(TurnTime.text), "1 min")
        let chip = try receipt(rows).receipt
        XCTAssertEqual([chip.fileCount, chip.added, chip.removed], [4, 42, 7])
        XCTAssertNil(try receipt(rows).seconds, "the time is said once, on the work line")
    }

    func testTheRepliesBetweenStepsFoldWithThemAndTheLastOneStaysOut() throws {
        let entries = [
            PhoneEntry(i: 1, role: .user, text: "Fix it", at: at(0)),
            PhoneEntry(i: 2, role: .assistant, text: "On it.", at: at(5)),
            PhoneEntry(i: 3, role: .tool, text: "Reading a.swift", at: at(10)),
            PhoneEntry(i: 4, role: .assistant, text: "Found it.", at: at(20)),
            PhoneEntry(i: 5, role: .tool, text: "Editing a.swift", at: at(30)),
            PhoneEntry(i: 6, role: .assistant, text: "Fixed.", at: at(45)),
        ]
        let rows = SessionModel.chat(entries, receipts: [], working: false)
        XCTAssertEqual(kinds(rows), ["user", "work 2", "reply"])
        XCTAssertEqual(try work(rows).items.map(\.i), [2, 3, 4, 5])
        XCTAssertEqual(try work(rows).seconds, 45)
        XCTAssertEqual(rows.last?.id, "r6")
        // A turn without a step has no work line: its replies are all said.
        let talk = SessionModel.chat([entries[0], entries[1], entries[5]], receipts: [], working: false)
        XCTAssertEqual(kinds(talk), ["user", "reply", "reply"])
    }

    func testAFailureNeverPutRightIsSaidOnTheLine() throws {
        let failed = [
            PhoneEntry(i: 1, role: .user, text: "Test it"),
            PhoneEntry(i: 2, role: .tool, text: "Running npm test (failed)\n2 failing"),
            PhoneEntry(i: 3, role: .tool, text: "Editing a.js"),
            PhoneEntry(i: 4, role: .assistant, text: "Two tests fail."),
        ]
        XCTAssertEqual(try work(SessionModel.chat(failed, receipts: [], working: false)).failed, 1)
        let fixed = failed.prefix(3) + [PhoneEntry(i: 5, role: .tool, text: "Running npm test\n41 passing"), failed[3]]
        XCTAssertEqual(try work(SessionModel.chat(Array(fixed), receipts: [], working: false)).failed, 0)
    }

    func testWhileItWorksItsLastTurnsLineIsLive() throws {
        let entries = [
            PhoneEntry(i: 1, role: .user, text: "Fix it"),
            PhoneEntry(i: 2, role: .tool, text: "Reading a.swift"),
            PhoneEntry(i: 3, role: .assistant, text: "Fixed."),
            PhoneEntry(i: 4, role: .user, text: "And the docs?", at: at(0)),
        ]
        let rows = SessionModel.chat(entries, receipts: [], working: true)
        XCTAssertEqual(kinds(rows), ["user", "work 1", "reply", "user", "live"], "a turn with no step yet is live too")
        XCTAssertEqual(try work(rows, 1).start, at(0))
        XCTAssertEqual(kinds(SessionModel.chat(entries, receipts: [], working: false)), ["user", "work 1", "reply", "user"])
        XCTAssertEqual(SessionModel.chat([], receipts: [], working: true).map(\.id), ["w-live"])
    }

    /// The receipt is written once the turn's checks are in: the owner's next message can come
    /// first. It still goes under the turn that ended it.
    func testAReceiptGoesWithTheTurnThatEndedIt() throws {
        let entries = [
            PhoneEntry(i: 1, role: .user, text: "Fix it"),
            PhoneEntry(i: 2, role: .tool, text: "Editing a.swift"),
            PhoneEntry(i: 3, role: .assistant, text: "Fixed."),
            PhoneEntry(i: 4, role: .user, text: "Thanks, now the docs"),
            PhoneEntry(i: 5, role: .note, text: "Proof · Changed 1 file · tests passed (3) · risk low: small, tested change"),
            PhoneEntry(i: 6, role: .tool, text: "Editing README.md"),
            PhoneEntry(i: 7, role: .assistant, text: "Done."),
        ]
        let known = PhoneReceipt(i: 5, risk: "low", why: "", fileCount: 1, rows: [.init(mark: .good, text: "3 tests passed")], after: 3)
        XCTAssertEqual(SessionModel.chat(entries, receipts: [known], working: false).map(\.id), ["u1", "w1", "r3", "c5", "u4", "w4", "r7"])
        // Without "after" (an older Mac): where it came.
        var older = known
        older.after = nil
        XCTAssertEqual(SessionModel.chat(entries, receipts: [older], working: false).map(\.id), ["u1", "w1", "r3", "u4", "w4", "r7", "c5"])
    }

    /// A receipt older than those the Mac sends (receipts?tail) is read from its entry's words.
    func testAReceiptKnownOnlyByItsWordsStillGetsItsLine() throws {
        let note = PhoneEntry(i: 9, role: .note, text: "Proof · Changed 3 files · tests failed (2) · risk high: its tests failed")
        let rows = SessionModel.chat([PhoneEntry(i: 8, role: .user, text: "Go"), note], receipts: [], working: false)
        XCTAssertEqual(kinds(rows), ["user", "receipt"])
        let found = try receipt(rows).receipt
        XCTAssertEqual(found.fileCount, 3)
        XCTAssertEqual(found.testsRow, PhoneReceipt.Row(mark: .bad, text: "2 tests failed"))
        XCTAssertEqual(found.risk, "high")
        XCTAssertEqual(found.why, "its tests failed")
        XCTAssertNil(found.cost)
        XCTAssertEqual(PhoneReceipt.testsRow(words: "tests passed (43), but a test was weakened"), .init(mark: .bad, text: "43 tests passed"))
        XCTAssertEqual(PhoneReceipt.testsRow(words: "tests passed (5) before its last edits"), .init(mark: .warn, text: "Tests ran before its last edits"))
        XCTAssertEqual(PhoneReceipt.testsRow(words: "no tests run"), .init(mark: .warn, text: "No tests run"))
        XCTAssertEqual(PhoneReceipt.testsRow(words: "tests didn't finish"), .init(mark: .warn, text: "Tests didn’t finish"))
        // Any other note is a note.
        let plain = SessionModel.chat([PhoneEntry(i: 1, role: .note, text: "Session resumed")], receipts: [], working: false)
        XCTAssertEqual(kinds(plain), ["note"])
    }

    func testATurnWithNoWorkLineSaysItsTimeOnItsReceipt() throws {
        let entries = [
            PhoneEntry(i: 1, role: .user, text: "Tidy the copy", at: at(0)),
            PhoneEntry(i: 2, role: .assistant, text: "Done.", at: at(180)),
            PhoneEntry(i: 3, role: .note, text: "Proof · Changed 1 file · no tests run · risk low: small change", at: at(190)),
        ]
        let rows = SessionModel.chat(entries, receipts: [], working: false)
        XCTAssertEqual(kinds(rows), ["user", "reply", "receipt"])
        XCTAssertEqual(try receipt(rows).seconds, 180, "from the owner's message to the reply")
        let parts = ReceiptLine.parts(try receipt(rows))
        XCTAssertEqual(parts.words.map(\.text), ["No tests run", "3 min"])
    }

    // MARK: - Words

    func testStepsAreSaidDoneOnceDone() {
        func step(_ text: String) -> PhoneEntry { PhoneEntry(i: 1, role: .tool, text: text) }
        XCTAssertEqual(step("Reading TODO.md").stepWords(running: false), "Read TODO.md")
        XCTAssertEqual(step("Reading TODO.md").stepWords(running: true), "Reading TODO.md")
        XCTAssertEqual(step("Running npm test (failed)\n2 failing").stepWords(running: false), "Ran npm test")
        XCTAssertEqual(step("Running tests · 3 of 41…").stepWords(running: true), "Running tests · 3 of 41")
        XCTAssertEqual(step("Agent: review the share flow").stepWords(running: false), "Agent: review the share flow")
        XCTAssertEqual(step("Running npm test (failed)").stepKey, step("Ran npm test").stepKey)
        XCTAssertEqual(step("Ran the tests: 2 failed").stepKey, "ran the tests")
        XCTAssertTrue(step("Running npm test (failed)").failedStep)
        XCTAssertFalse(step("Running npm test").failedStep)
        XCTAssertEqual(step("Reading TODO.md").stepIcon, "doc.text")
        XCTAssertEqual(step("Running the tests: 41 passed").stepIcon, "apple.terminal")
        XCTAssertEqual(step("Editing PairingSheet.swift").stepIcon, "pencil")
        XCTAssertEqual(step("Scanning a QR code in the simulator").stepIcon, "iphone")
    }

    func testATurnsTimeInWords() {
        XCTAssertEqual(TurnTime.text(40), "40 s")
        XCTAssertEqual(TurnTime.text(552), "9 min")
        XCTAssertEqual(TurnTime.text(3600), "1 h")
        XCTAssertEqual(TurnTime.text(3900), "1 h 5 min")
        XCTAssertEqual(TurnTime.spoken(61), "1 minute")
        XCTAssertEqual(TurnTime.spoken(3900), "1 hour 5 minutes")
    }

    func testAReceiptsCostTimeAndCountsComeFromTheMac() throws {
        let data = Data("""
        {"id": 5, "receipts": [{"i": 15, "at": "", "after": 14, "text": "Proof · …", "receipt": {
          "file_count": 4, "files": ["a", "b", "c", "d"], "risk": "low", "why": "small, tested change",
          "tests": {"state": "passed", "passed_count": 43}, "check": null, "elapsed": 552, "cost": 1.19,
          "added": 42, "removed": 7}},
          {"i": 21, "text": "Proof · …", "receipt": {"file_count": 0, "tests": null, "elapsed": 0, "cost": 0.0}}]}
        """.utf8)
        let receipts = try JSONDecoder().decode(PhoneReceipts.self, from: data).receipts
        XCTAssertEqual(receipts.count, 2)
        XCTAssertEqual(receipts[0].cost, 1.19)
        XCTAssertEqual(receipts[0].seconds, 552)
        XCTAssertEqual(receipts[0].added, 42)
        XCTAssertEqual(receipts[0].removed, 7)
        XCTAssertEqual(receipts[0].after, 14)
        // A Mac that doesn't know (0) or doesn't say: nothing said.
        XCTAssertNil(receipts[1].cost)
        XCTAssertNil(receipts[1].seconds)
        XCTAssertNil(receipts[1].added)
        XCTAssertNil(receipts[1].after)
    }

    func testTheReceiptsLineAndTheChipInWords() throws {
        let rows = SessionModel.chat(DemoBackend.restartTranscript(now: Date()), receipts: DemoBackend.restartReceipts, working: false)
        let first = ReceiptLine.parts(try receipt(rows))
        XCTAssertEqual(first.mark, "✓")
        XCTAssertEqual(first.words.map(\.text), ["43 tests passed", "$1.19"])
        XCTAssertEqual(first.spoken, "Receipt: 43 tests passed, $1.19")
        XCTAssertEqual(ReceiptLine.parts(try receipt(rows, 1)).words.map(\.text), ["Restart test passed", "$0.13"])
        XCTAssertEqual(FilesChip.spoken(try receipt(rows).receipt), "4 files changed, 42 lines added, 7 removed. See the changes")
        // A risky turn says so, whatever its tests did.
        var risky = try receipt(rows)
        risky.receipt.risk = "high"
        risky.receipt.why = "it touches auth"
        XCTAssertEqual(ReceiptLine.parts(risky).words.map(\.text), ["43 tests passed", "$1.19", "High risk"])
        XCTAssertEqual(ReceiptLine.parts(risky).spoken, "Receipt: 43 tests passed, $1.19, high risk: it touches auth")
    }

    // MARK: - The model

    /// Worked out with the rows, and again when the receipts come (their cost and counts).
    func testTheModelWorksOutTheChatWhenTheEntriesOrReceiptsChange() async {
        let demo = DemoBackend.shared
        demo.reset()
        let model = SessionModel(id: 11, backend: demo)
        model.apply(demo.view(11))
        XCTAssertEqual(kinds(model.chatRows), ["user", "work 12", "reply", "receipt", "user", "work 3", "reply", "receipt"])
        if case .receipt(let early) = model.chatRows[3].kind {
            XCTAssertNil(early.receipt.cost, "known by its words only, before the receipts come")
        }
        await model.loadReceipts()
        guard case .receipt(let turn) = model.chatRows[3].kind else { return XCTFail("no receipt") }
        XCTAssertEqual(turn.receipt.cost, 1.19)
        XCTAssertEqual(turn.receipt.added, 42)
    }
}
