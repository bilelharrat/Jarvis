import XCTest
@testable import EdenCode

/// The iPhone's Changes, redesigned (2026-11-11, mockups 06-changes A): the receipt's "6 min ·
/// $0.38 · Opus 5.5", each file's dot and words, a file's rows (line numbers, a header per
/// change, the unchanged lines folded between them, Keep and Undo, the owner's comments under
/// their lines), Discard, Commit and Create PR. On the demo's data and the Mac's answers.
final class ChangesTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try LiveBackend.decode(T.self, Data(json.utf8))
    }

    private var share: PhoneChanges.File { DemoBackend.shared.changesNow.files[0] }

    override func setUp() {
        super.setUp()
        DemoBackend.shared.reset()
    }

    // MARK: - What the Mac sends

    func testAReceiptSaysWhatTheTurnTookCostAndRanOn() throws {
        let receipts = try decode(PhoneReceipts.self, """
        {"id": 5, "receipts": [{"i": 7, "text": "Proof", "receipt": {"file_count": 4, "risk": "low", "why": "small",
          "tests": {"state": "passed", "passed_count": 41}, "elapsed": 372, "cost": 0.3812, "model": "Claude Opus 5.5"}},
          {"i": 9, "text": "Proof", "receipt": {"file_count": 1, "risk": "low", "why": "", "tests": null}},
          {"i": 11, "text": "Proof", "receipt": {"file_count": 1, "risk": "low", "why": "", "tests": null, "elapsed": 40,
           "routed": {"model": "claude-sonnet", "label": "Sonnet 5.5"}}}]}
        """)
        XCTAssertEqual(receipts.receipts[0].meta, "6 min · $0.38 · Opus 5.5")
        XCTAssertEqual(receipts.receipts[0].seconds, 372)
        // A Mac that says none of it (before 2026-11-11): no line at all.
        XCTAssertEqual(receipts.receipts[1].meta, "")
        // A routed turn says the model Model Router picked; no cost, no cost said.
        XCTAssertEqual(receipts.receipts[2].meta, "40 s · Sonnet 5.5")
        XCTAssertEqual(PhoneReceipt.duration(3_900), "1 h 5 min")
        XCTAssertEqual(PhoneReceipt.duration(7_200), "2 h")
        XCTAssertEqual(DemoBackend.receipt.meta, "6 min · $0.38 · Opus 5.5")
    }

    func testAChangeKnowsWhereItIsAndWhereItEnds() throws {
        let changes = try decode(PhoneChanges.self, """
        {"id": 5, "view": "turn", "git": true, "files": [{"path": "web/chat/share.js", "status": "M", "added": 2, "removed": 1,
          "hunks": [{"id": "h1", "n": 1, "old_start": 39, "old_count": 6, "new_start": 39, "new_count": 7,
                     "header": "export async function share(chat) {", "where": "share",
                     "lines": [[" ", "a"], ["-", "b"], ["+", "B"], ["+", "C"]], "cut": 3, "kept": false},
                    {"id": "h2", "n": 2, "old_start": 60, "new_start": 61, "header": "", "where": "shareFailed",
                     "lines": [[" ", "x"], ["+", "y"]], "kept": true}]},
          {"path": "README", "status": "A", "added": 1, "removed": 0, "hunks": []}],
         "totals": {"files": 9, "added": 60, "removed": 6, "hunks": 2}}
        """)
        let file = changes.files[0]
        XCTAssertEqual(file.hunks[0].newCount, 7, "the Mac's count, cut lines and all")
        XCTAssertEqual(file.hunks[0].newEnd, 46)
        XCTAssertEqual(file.hunks[0].title, "export async function share(chat)")
        XCTAssertEqual(file.hunks[1].newCount, 2, "counted from its lines when the Mac doesn't say")
        XCTAssertEqual(file.hunks[1].title, "shareFailed")
        XCTAssertEqual([changes.totalFiles, changes.totalAdded, changes.totalRemoved], [9, 60, 6])
        XCTAssertEqual(file.name, "share.js")
        XCTAssertEqual(file.folder, "web/chat")
        XCTAssertEqual(file.toReview, 1)
        XCTAssertFalse(file.reviewed)
        XCTAssertTrue(changes.files[1].isNew)
        XCTAssertFalse(changes.files[1].reviewed, "nothing to keep is never reviewed")
    }

    func testCreatePRReadsTheDraftInsideTheMacsEvent() {
        // What the Mac's pr_draft answers (companion_code: the code_pr_draft event's own fields).
        let answer = CodeActionResult(["ok": true, "code_pr_draft": [
            "key": "id:5", "note": "", "draft": ["title": "Share a chat's photo once it's uploaded", "body": "Waits for the upload.", "base": "main"],
        ]])
        // Where the first phone build looked for the title: nothing there, so every Create PR
        // said it couldn't write the description.
        XCTAssertNil(answer["code_pr_draft"]?["title"])
        let draft = PullRequestDraft.read(answer)
        XCTAssertEqual(draft.title, "Share a chat's photo once it's uploaded")
        XCTAssertEqual(draft.body, "Waits for the upload.")
        let none = PullRequestDraft.read(CodeActionResult(["ok": true, "code_pr_draft": ["key": "id:5", "draft": .null, "note": "This isn't on GitHub."]]))
        XCTAssertEqual(none.title, "")
        XCTAssertEqual(none.note, "This isn't on GitHub.")
    }

    func testCommitsAnswersDecode() throws {
        let written = try decode(PhoneCommitResult.self, #"{"ok": true, "message": "Fix it", "said": ""}"#)
        XCTAssertEqual(written, PhoneCommitResult(ok: true, message: "Fix it"))
        let waiting = try decode(PhoneCommitResult.self, #"{"ok": true, "waiting": true, "said": "Your Mac asks first"}"#)
        XCTAssertTrue(waiting.waiting)
        let file = try decode(PhoneChangedFile.self, #"{"id": 5, "path": "a.py", "file": {"path": "a.py", "added": 1, "removed": 0, "hunks": []}}"#)
        XCTAssertEqual(file.file?.path, "a.py")
        XCTAssertNil(try decode(PhoneChangedFile.self, #"{"id": 5, "path": "a.py", "file": null}"#).file)
    }

    // MARK: - The list's words

    func testEachFileSaysWhatsLeftAndItsDotMeansReviewed() {
        let files = DemoBackend.shared.changesNow.files
        XCTAssertEqual(files.map(\.name), ["share.js", "ShareSheet.swift", "upload.js", "share.test.js"])
        XCTAssertEqual(files.map(\.folder), ["web/chat", "ios", "web/chat", "web/chat/tests"])
        XCTAssertEqual(FileState(files[0], comments: 1).line, "2 changes to review · 1 comment")
        XCTAssertEqual(FileState(files[0]).dot, .toReview)
        XCTAssertEqual(FileState(files[1]).line, "Kept")
        XCTAssertEqual(FileState(files[1]).dot, .reviewed)
        XCTAssertEqual(FileState(files[2]).line, "1 change to review")
        XCTAssertEqual(FileState(files[3]).line, "New file · Kept")
        XCTAssertEqual(FileState(files[3]).dot, .reviewed, "the dot says reviewed, never git's status")
        let binary = PhoneChanges.File(path: "logo.png", added: 0, removed: 0, hunks: [], binary: true)
        XCTAssertEqual(FileState(binary).dot, .none)
        XCTAssertEqual(FileState(binary).words, "A binary file")
        // The mockup's numbers: 4 files, +60 −6, 3 changes not kept.
        let changes = DemoBackend.shared.changesNow
        XCTAssertEqual([changes.totalFiles, changes.totalAdded, changes.totalRemoved, changes.unkeptHunks.count], [4, 60, 6, 3])
        XCTAssertEqual(files.map(\.added), [14, 6, 9, 31])
    }

    // MARK: - A file's rows

    func testAFilesRowsAreItsChangesWithTheUnchangedLinesFoldedBetween() {
        let rows = DiffRows.rows(share)
        let headers = rows.compactMap { row -> String? in
            if case .header(_, let title, let line) = row { return "\(title) · Line \(line)" } else { return nil }
        }
        XCTAssertEqual(headers, ["async function share(chat) · Line 39", "function shareFailed(err) · Line 61", "export function canShare(chat) · Line 87"])
        let folds = rows.compactMap { row -> String? in
            if case .fold(let start, let count) = row { return "\(count) from \(start)" } else { return nil }
        }
        XCTAssertEqual(folds, ["16 from 45", "21 from 66"], "the mockup's 16 and 21 lines that didn't change")
        // The first change's numbers: the new file's, the old one's for the removed line.
        let first = rows.compactMap { row -> String? in
            if case .line(let hunk, let line, _) = row, hunk == "h1" { return "\(line.number)\(line.kind == .added ? "+" : line.kind == .removed ? "-" : " ")" }
            return nil
        }
        XCTAssertEqual(first, ["39 ", "40 ", "41-", "41+", "42+", "43 ", "44 "])
        // Keep and Undo under the two not kept, the hint on the first; the third is Kept.
        let ends = rows.compactMap { row -> String? in
            switch row {
            case .actions(let hunk, _, let hint): "\(hunk) actions\(hint ? " hint" : "")"
            case .kept(let hunk, _): "\(hunk) kept"
            default: nil
            }
        }
        XCTAssertEqual(ends, ["h1 actions hint", "h2 actions", "h3 kept"])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "every row has its own id")
    }

    func testACommentShowsUnderItsLineOnlyWhileTheLineSaysTheSame() {
        let comment = SentComment(path: share.path, line: 42, removed: false, excerpt: "const url = img?.remoteUrl ?? img?.localFile;",
                                  text: "Don’t fall back to the local file.", state: .sent)
        let rows = DiffRows.rows(share, comments: [comment])
        guard let index = rows.firstIndex(where: { if case .comment = $0 { true } else { false } }) else { return XCTFail("no comment row") }
        guard case .line(_, let line, let commented) = rows[index - 1] else { return XCTFail("not under a line") }
        XCTAssertEqual(line.number, 42)
        XCTAssertEqual(line.kind, .added)
        XCTAssertTrue(commented)
        // The same number on the removed side, or other words on that line, isn't its line.
        let elsewhere = SentComment(path: share.path, line: 42, removed: true, excerpt: comment.excerpt, text: "x")
        let changed = SentComment(path: share.path, line: 42, removed: false, excerpt: "something else", text: "x")
        XCTAssertFalse(DiffRows.rows(share, comments: [elsewhere, changed]).contains { if case .comment = $0 { true } else { false } })
    }

    func testAnOpenedFoldShowsItsLinesAndFoldsWhatsLeft() {
        let rows = DiffRows.rows(share, opened: [45: ["a", "b", "c"]])
        let between = rows.compactMap { row -> String? in
            switch row {
            case .line(let hunk, let line, _) where hunk.isEmpty: "\(line.number) \(line.text)"
            case .fold(let start, let count): "fold \(count) from \(start)"
            default: nil
            }
        }
        XCTAssertEqual(between, ["45 a", "46 b", "47 c", "fold 13 from 48", "fold 21 from 66"])
        let all = DiffRows.rows(share, opened: [45: Array(repeating: "x", count: 16)])
        XCTAssertFalse(all.contains { $0 == .fold(start: 45, count: 16) || $0.id == "f:61" })
    }

    func testCredentialsBinaryAndTooBigFilesSayWhy() {
        func note(_ file: PhoneChanges.File) -> String? {
            if case .note(_, let text) = DiffRows.rows(file).first { return text } else { return nil }
        }
        XCTAssertEqual(note(.init(path: ".env", added: 1, removed: 0, hunks: [], sensitive: true)), "Credentials: changed, lines withheld.")
        XCTAssertEqual(note(.init(path: "a.png", added: 0, removed: 0, hunks: [], binary: true)), "A binary file changed.")
        XCTAssertEqual(note(.init(path: "big.json", added: 9_000, removed: 0, hunks: [], omitted: true)), "Too big to show here: open it on your Mac.")
        let cut = PhoneChanges.File(path: "a.py", added: 1, removed: 0, hunks: [
            .init(id: "h9", n: 1, lines: PhoneChanges.Line.number([["+", "x"]], oldStart: 1, newStart: 1), cut: 1_200),
        ])
        XCTAssertTrue(DiffRows.rows(cut).contains(.cut(hunk: "h9", count: 1_200)))
        XCTAssertEqual(DiffRow.cutWords(1_200), "1200 more lines on your Mac.")
        XCTAssertEqual(DiffRow.cutWords(1), "1 more line on your Mac.")
    }

    func testAWrappedLineKeepsItsIndent() {
        XCTAssertEqual(NumberedLine.indent("  const url = x;").0, 2)
        XCTAssertEqual(NumberedLine.indent("  const url = x;").1, "const url = x;")
        XCTAssertEqual(NumberedLine.indent("\tif (x) {").0, 4)
        XCTAssertEqual(NumberedLine.indent("}").0, 0)
    }

    // MARK: - Keep, Undo, Discard, comments and Commit, on the demo

    @MainActor func testKeepUndoAndDiscardGoThroughTheMac() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        let model = ChangesModel(id: 5)
        model.attach(store)
        await model.load()
        XCTAssertEqual(model.files.count, 4)
        XCTAssertEqual(model.receipt?.meta, "6 min · $0.38 · Opus 5.5")
        XCTAssertEqual(model.unkept, ["h1", "h2", "h5"])
        await model.keep("h1", kept: false)
        XCTAssertEqual(model.unkept, ["h2", "h5"])
        await model.keep("h1", kept: true)
        XCTAssertEqual(model.unkept, ["h1", "h2", "h5"], "Kept, tapped, isn't kept any more")
        await model.undo("h5")
        XCTAssertEqual(model.files.map(\.name), ["share.js", "ShareSheet.swift", "share.test.js"], "upload.js had one change: it goes")
        XCTAssertEqual(model.said, "Undid 1 change.")
        // Discard: every change not kept, and only those.
        await model.discard()
        XCTAssertEqual(model.unkept, [])
        XCTAssertEqual(model.files.map(\.toReview), [0, 0, 0])
        XCTAssertEqual(model.files[0].hunks.map(\.id), ["h3"])
    }

    /// Mark reviewed (the end of a file's diff, a long press on its row): every change in it
    /// not kept yet is kept, and only that file's; its dot goes green.
    @MainActor func testMarkReviewedKeepsEveryChangeLeftInThatFileOnly() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        let model = ChangesModel(id: 5)
        model.attach(store)
        await model.load()
        XCTAssertEqual(FileState(model.files[0]).dot, .toReview)
        await model.markReviewed("web/chat/share.js")
        XCTAssertEqual(model.unkept, ["h5"], "upload.js's change is left alone")
        XCTAssertEqual(FileState(model.files[0]).dot, .reviewed)
        XCTAssertEqual(FileState(model.files[0]).line, "Kept")
        await model.markReviewed("ios/ShareSheet.swift")  // (reviewed already: nothing to do)
        XCTAssertEqual(model.unkept, ["h5"])
    }

    /// The file shown went (its last change undone): the one that slid into its place shows,
    /// else the one before it; never back to the first file.
    func testWhenTheFileShownGoesTheNearestOneShows() {
        let was = ["a", "b", "c", "d"]
        XCTAssertEqual(FileDiffScreen.nearest(to: "c", was: was, now: ["a", "b", "d"]), "d")
        XCTAssertEqual(FileDiffScreen.nearest(to: "d", was: was, now: ["a", "b", "c"]), "c")
        XCTAssertEqual(FileDiffScreen.nearest(to: "b", was: was, now: ["a", "d"]), "d", "c went too")
        XCTAssertEqual(FileDiffScreen.nearest(to: "c", was: was, now: ["a", "b"]), "b")
        XCTAssertEqual(FileDiffScreen.nearest(to: "x", was: was, now: ["b"]), "b")
    }

    @MainActor func testACommentIsRememberedUnderItsLine() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        LineComments.shared.reset()
        let model = ChangesModel(id: 5)
        model.attach(store)
        await model.load()
        let line = try XCTUnwrap(model.files[0].hunks[0].lines.first { $0.number == 42 && $0.kind == .added })
        await model.comment(path: "web/chat/share.js", line: line, text: "  Don’t fall back to the local file.  ")
        let sent = try XCTUnwrap(model.comments(on: "web/chat/share.js").first)
        XCTAssertEqual(sent.text, "Don’t fall back to the local file.")
        XCTAssertEqual(sent.state, .sent)
        XCTAssertEqual(FileState(model.files[0], comments: model.comments(on: "web/chat/share.js").count).line, "2 changes to review · 1 comment")
        // The same array each time until the comments change: the page that holds it isn't
        // drawn again for nothing.
        func same(_ a: [SentComment], _ b: [SentComment]) -> Bool {
            a.withUnsafeBufferPointer { x in b.withUnsafeBufferPointer { y in x.baseAddress == y.baseAddress } }
        }
        let first = model.comments(on: "web/chat/share.js")
        XCTAssertTrue(same(first, model.comments(on: "web/chat/share.js")))
        await model.comment(path: "web/chat/share.js", line: line, text: "And log it.")
        XCTAssertEqual(model.comments(on: "web/chat/share.js").map(\.text), ["Don’t fall back to the local file.", "And log it."])
        XCTAssertFalse(same(first, model.comments(on: "web/chat/share.js")))
        // Another Mac's session 5 isn't this one.
        XCTAssertEqual(LineComments.shared.all(LineComments.scope(mac: "https://other.invalid", session: 5)), [])
        LineComments.shared.reset()
    }

    @MainActor func testCommentsAreKeptOnThisIPhoneButNeverTheDemos() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "line-comments-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let mac = LineComments.scope(mac: "https://mac.local:8765", session: 5)
        let demo = LineComments.scope(mac: "https://demo-macbook-air.invalid:8765", session: 5)
        let first = LineComments(file: file)
        let sent = SentComment(path: "a.js", line: 3, removed: false, excerpt: "x", text: "why?")
        first.add(sent, to: mac)
        first.mark(sent.id, .sent, in: mac)
        first.add(SentComment(path: "a.js", line: 4, removed: false, excerpt: "y", text: "and this?"), to: mac)
        first.add(SentComment(path: "b.js", line: 1, removed: false, excerpt: "z", text: "demo"), to: demo)
        await first.written()
        let again = LineComments(file: file)
        XCTAssertEqual(again.all(mac).map(\.text), ["why?", "and this?"])
        XCTAssertEqual(again.all(mac).map(\.state), [.sent, .failed], "one still sending when the app went: not sent")
        XCTAssertEqual(again.all(demo), [], "the demo's are never written down")
        // Past the most kept, the oldest go first.
        let old = SentComment(path: "a.js", line: 1, removed: false, excerpt: "", text: "old", at: Date(timeIntervalSince1970: 1))
        let new = SentComment(path: "a.js", line: 2, removed: false, excerpt: "", text: "new", at: Date(timeIntervalSince1970: 3))
        let other = SentComment(path: "c.js", line: 2, removed: false, excerpt: "", text: "other", at: Date(timeIntervalSince1970: 2))
        let kept = LineComments.newest(["s1": [old, new], "s2": [other]], most: 2)
        XCTAssertEqual(kept["s1"]?.map(\.text), ["new"])
        XCTAssertEqual(kept["s2"]?.map(\.text), ["other"])
    }

    @MainActor func testCommitWritesAMessageThenCommitsTheSessionsChanges() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        let model = ChangesModel(id: 5)
        model.attach(store)
        await model.load()
        let written = await model.writeMessage()
        let message = try XCTUnwrap(written)
        XCTAssertTrue(message.hasPrefix("Share a chat's photo once its upload is done"))
        XCTAssertEqual(model.files.count, 4, "writing a message commits nothing")
        let committed = await model.commit(message: message)
        XCTAssertTrue(committed)
        XCTAssertEqual(model.said, "Committed 3f2a9c1: Share a chat's photo once its upload is done")
        XCTAssertEqual(model.files, [], "committed changes leave the session's view")
        let empty = await model.commit(message: "   ")
        XCTAssertFalse(empty)
    }

    @MainActor func testAnOlderMacSaysToUpdateItForCommit() async throws {
        final class OlderMac: CodeBackend, @unchecked Sendable {
            func home() async throws -> PhoneHome { PhoneHome(sessions: [], attention: [], pinned: nil, exterminator: []) }
            func options() async throws -> PhoneOptions { DemoBackend.shared.optionsNow }
            func session(id: Int, after: Int, seen: Int, v: String, wait: Int) async throws -> PhoneView { PhoneView(id: id) }
            func send(id: Int, text: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func send(id: Int, text: String, pictures: [CodeAttachment]) async throws -> PhoneOK { PhoneOK(ok: true) }
            func steer(id: Int, text: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func stop(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            func answer(card: String, choice: String, feedback: String?) async throws -> PhoneOK { PhoneOK(ok: true) }
            func setMode(id: Int, mode: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func setModel(id: Int, ref: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?) async throws -> PhoneOK { PhoneOK(ok: true) }
            func land(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            func discard(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            func unpin() async throws -> PhoneOK { PhoneOK(ok: true) }
            func changes(id: Int, view: String) async throws -> PhoneChanges { DemoBackend.shared.changesNow }
            func hunk(id: Int, hunks: [String], action: String, view: String) async throws -> PhoneHunkResult { throw JarvisError.unsupported }
            func comment(id: Int, comments: [PhoneComment]) async throws -> PhoneOK { PhoneOK(ok: true) }
            func receipts(id: Int) async throws -> PhoneReceipts { PhoneReceipts(receipts: []) }
            func todos() async throws -> PhoneTodos { PhoneTodos(cards: []) }
            func startTodo(card: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func usage() async throws -> PhoneUsage { PhoneUsage() }
            func openPullRequest(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            func action(_ name: String, session: Int?, fields: [String: JSONValue], timeout: TimeInterval) async throws -> CodeActionResult { CodeActionResult([:]) }
            func termOpen(id: Int) async throws -> PhoneTermOpened { PhoneTermOpened(term: "", next: 0) }
            func termRead(term: String, after: Int, wait: Int) async throws -> PhoneTermChunk { PhoneTermChunk(data: "", next: 0, dropped: false, exited: false) }
            func termWrite(term: String, data: String) async throws {}
            func termResize(term: String, cols: Int, rows: Int) async throws {}
            func termClose(term: String) async throws {}
        }
        let older: any CodeBackend = OlderMac()
        do {
            _ = try await older.commit(id: 5, message: "m", view: "turn")
            XCTFail("an older Mac has no commit")
        } catch {
            XCTAssertEqual(error as? JarvisError, .unsupported)
        }
        let lines = try await older.unchangedLines(id: 5, path: "a.js", start: 45, end: 60)
        XCTAssertNil(lines, "an older Mac's action answers without the lines")
        // On the screen: Commit and a fold say to update the Mac, in words.
        final class OldestMac: CodeBackend, @unchecked Sendable {
            let base = OlderMac()
            func home() async throws -> PhoneHome { try await base.home() }
            func options() async throws -> PhoneOptions { try await base.options() }
            func session(id: Int, after: Int, seen: Int, v: String, wait: Int) async throws -> PhoneView { PhoneView(id: id) }
            func send(id: Int, text: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func send(id: Int, text: String, pictures: [CodeAttachment]) async throws -> PhoneOK { PhoneOK(ok: true) }
            func steer(id: Int, text: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func stop(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            func answer(card: String, choice: String, feedback: String?) async throws -> PhoneOK { PhoneOK(ok: true) }
            func setMode(id: Int, mode: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func setModel(id: Int, ref: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?) async throws -> PhoneOK { PhoneOK(ok: true) }
            func land(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            func discard(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            func unpin() async throws -> PhoneOK { PhoneOK(ok: true) }
            func changes(id: Int, view: String) async throws -> PhoneChanges { DemoBackend.shared.changesNow }
            func hunk(id: Int, hunks: [String], action: String, view: String) async throws -> PhoneHunkResult { throw JarvisError.unsupported }
            func comment(id: Int, comments: [PhoneComment]) async throws -> PhoneOK { PhoneOK(ok: true) }
            func receipts(id: Int) async throws -> PhoneReceipts { PhoneReceipts(receipts: []) }
            func todos() async throws -> PhoneTodos { PhoneTodos(cards: []) }
            func startTodo(card: String) async throws -> PhoneOK { PhoneOK(ok: true) }
            func usage() async throws -> PhoneUsage { PhoneUsage() }
            func openPullRequest(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
            // (what a Mac before 2026-11-11 answers an action it doesn't have)
            func action(_ name: String, session: Int?, fields: [String: JSONValue], timeout: TimeInterval) async throws -> CodeActionResult {
                throw JarvisError.rejected("not something the phone can do")
            }
            func termOpen(id: Int) async throws -> PhoneTermOpened { PhoneTermOpened(term: "", next: 0) }
            func termRead(term: String, after: Int, wait: Int) async throws -> PhoneTermChunk { PhoneTermChunk(data: "", next: 0, dropped: false, exited: false) }
            func termWrite(term: String, data: String) async throws {}
            func termResize(term: String, cols: Int, rows: Int) async throws {}
            func termClose(term: String) async throws {}
        }
        let model = ChangesModel(id: 5)
        model.backendForTests = OldestMac()
        await model.load()
        let committed = await model.commit(message: "Fix it")
        XCTAssertFalse(committed)
        XCTAssertEqual(model.said, ChangesModel.updateTheMac)
        await model.open(path: "web/chat/share.js", start: 45, count: 16)
        XCTAssertEqual(model.said, "Eden Code on your Mac can’t show these lines yet: update it there.")
        XCTAssertNil(model.problem, "not an error: an older Mac")
    }

    /// A new answer (a Keep brings every file back, decoded anew) keeps what didn't change as it
    /// was: the same values in the same storage, so the pages and rows that show it hold the
    /// same bytes and aren't drawn again (iOS compares them so, not by ==).
    func testANewAnswerKeepsWhatDidntChangeAsItWas() throws {
        func answer(keptFirst: Bool) throws -> PhoneChanges {
            try decode(PhoneChanges.self, """
            {"id": 5, "view": "turn", "git": true, "files": [
              {"path": "web/chat/share-sheet-helpers.js", "status": "M", "added": 2, "removed": 1, "hunks": [
                {"id": "h1", "n": 1, "old_start": 4, "new_start": 4, "new_count": 3, "header": "export async function share(chat) {",
                 "lines": [[" ", "const url = await upload(chat.file);"], ["-", "return localFile(chat);"], ["+", "return url ?? fallback(chat);"]],
                 "cut": 0, "kept": \(keptFirst)},
                {"id": "h2", "n": 2, "old_start": 40, "new_start": 40, "new_count": 2, "header": "function shareFailed(error) {",
                 "lines": [["+", "console.warn('share failed', error.message);"], [" ", "return null;"]], "cut": 0, "kept": false}]},
              {"path": "ios/ShareSheetController.swift", "status": "M", "added": 1, "removed": 0, "hunks": [
                {"id": "h3", "n": 3, "old_start": 9, "new_start": 9, "new_count": 1, "header": "final class ShareSheetController {",
                 "lines": [["+", "private let presenter = SharePresenter()"]], "cut": 0, "kept": false}]}]}
            """)
        }
        func same<T>(_ a: [T], _ b: [T]) -> Bool {
            a.withUnsafeBufferPointer { x in b.withUnsafeBufferPointer { y in x.baseAddress == y.baseAddress } }
        }
        func at(_ text: String) -> UnsafeRawPointer? {
            text.utf8.withContiguousStorageIfAvailable { UnsafeRawPointer($0.baseAddress) } ?? nil
        }
        let old = try answer(keptFirst: false)
        let new = try answer(keptFirst: true)
        XCTAssertFalse(same(new.files[1].hunks, old.files[1].hunks), "(two answers: their own storage)")
        XCTAssertNotEqual(at(new.files[0].path), at(old.files[0].path), "(their own strings too)")
        let shared = ChangesSharing.share(new, with: old)
        XCTAssertEqual(shared, new, "the new answer, word for word")
        XCTAssertTrue(same(shared.files[1].hunks, old.files[1].hunks), "an unchanged file is the old one")
        XCTAssertEqual(at(shared.files[1].path), at(old.files[1].path))
        XCTAssertEqual(at(shared.files[0].path), at(old.files[0].path), "a changed file keeps its path's storage (every row holds it)")
        XCTAssertTrue(same(shared.files[0].hunks[1].lines, old.files[0].hunks[1].lines), "an unchanged change is the old one")
        XCTAssertTrue(same(shared.files[0].hunks[0].lines, old.files[0].hunks[0].lines), "a change kept keeps its lines")
        XCTAssertEqual(shared.files[0].hunks[0].title, "export async function share(chat)")
        XCTAssertEqual(at(shared.files[0].hunks[0].title), at(old.files[0].hunks[0].title), "and its title (its header row holds it)")
        XCTAssertNotEqual(shared.files[0].hunks[0].kept, old.files[0].hunks[0].kept)
        // The same answer again: the old one, whole.
        let again = ChangesSharing.share(try answer(keptFirst: false), with: old)
        XCTAssertTrue(same(again.files, old.files))
        // Each row the page makes from the old and the new file is the same row in the same
        // storage, but for the ones the Keep changed: h1's Keep (now Kept) and the hint, on h2.
        let before = DiffRows.rows(old.files[0])
        let after = DiffRows.rows(shared.files[0])
        let changed = after.filter { row in !before.contains { $0.id == row.id && $0 == row } }.map(\.id)
        XCTAssertEqual(changed, ["k:h1", "a:h2"])
    }
}
