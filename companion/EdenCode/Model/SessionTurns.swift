import Foundation

/// A session read as a chat, on the iPhone (the redesign's item 3 A, 2026-11-11:
/// docs/design/2026-11-11-iphone-redesign, 03-session-a). Each turn is the owner's words; one
/// line for the work it took ("Worked 9 min · 12 steps ›"), into which its steps and the replies
/// between them fold; Eden's last reply; one chip for the files it changed ("4 files +42 −7 ›",
/// the Changes screen); and its receipt as one quiet line ("✓ 43 tests passed · $1.19"). While
/// the turn runs, the same line is live: a spinner, the time so far and the step it's on.
/// The iPad keeps its own rows (SessionModel.Row).
struct ChatRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case user(PhoneEntry)
        case work(TurnWork)
        case reply(PhoneEntry)
        case note(PhoneEntry)
        case artifact(PhoneEntry)
        case receipt(TurnReceipt)
    }

    var kind: Kind
    /// The space above it (the mockup's session.css: 26 above the owner's words, 14 below
    /// them, 8 from a reply to its files chip, 12 between the rest). A work line keeps the
    /// space below it itself (10, or 12 under its steps once they're open).
    var top: Double
    var id: String
}

/// A transcript row as its view holds it: in the same box for as long as the row stays the
/// same (keep), a new box once it changes. iOS 27 draws a view again unless the values it holds
/// are the same in memory, byte for byte: it never asks a view's ==, and a view holding an enum
/// with words in it (ChatRow.Kind, SessionModel.Row) never compares the same (measured on
/// Changes, 2026-11-11: FilePage). The same box is the same pointer, so a row that didn't
/// change isn't drawn again when its list is (a new entry, a receipt, the turn ending).
final class Kept<Value: Identifiable & Equatable>: Identifiable where Value.ID == String {
    let value: Value
    init(_ value: Value) { self.value = value }
    var id: String { value.id }

    /// The new rows, each in its old box when it's the same as before.
    static func keep(_ new: [Value], from old: [Kept<Value>]) -> [Kept<Value>] {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return new.map { row in
            if let kept = before[row.id], kept.value == row { return kept }
            return Kept(row)
        }
    }

    /// The same boxes, in the same order.
    static func same(_ a: [Kept<Value>], _ b: [Kept<Value>]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { $0 === $1 }
    }
}

/// One turn's work, folded into one line.
struct TurnWork: Equatable {
    /// Its steps (the tool entries) and the replies between them, in order.
    var items: [PhoneEntry]
    var steps: Int
    /// Steps that failed and that no later step of the turn put right: the line says so, in
    /// red ("12 steps · 1 failed"), so a failure never hides in the fold.
    var failed: Int
    /// When the turn began (the owner's message) and when its last words came.
    var start: Date?
    var end: Date?
    /// The turn running now: the line says the time so far and what it's doing.
    var live: Bool

    /// How long it took, in seconds (nil without both times).
    var seconds: Int? { TurnTime.seconds(from: start, to: end) }
}

/// One turn's receipt: the chip for its files (when it changed some) and the quiet line.
struct TurnReceipt: Equatable {
    var receipt: PhoneReceipt
    /// The turn's time, said on the receipt's line when the turn has no work line to say it.
    var seconds: Int?
}

/// A turn's time in the words the work line uses: "40 s", "9 min", "1 h 5 min".
enum TurnTime {
    static func seconds(from start: Date?, to end: Date?) -> Int? {
        guard let start, let end else { return nil }
        let gone = end.timeIntervalSince(start)
        return gone >= 0 && gone.isFinite ? Int(gone) : nil
    }

    static func text(_ seconds: Int) -> String {
        if seconds < 60 { return "\(max(0, seconds)) s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }

    /// A finished turn's time, to the nearest minute, as its receipt says it everywhere else
    /// (Changes, the Live Activity, the Mac): 570 s is "10 min" there, so here too. (The live
    /// line counts up in whole minutes instead: text.)
    static func done(_ seconds: Int) -> String { PhoneReceipt.duration(max(0, seconds)) }

    static func doneSpoken(_ seconds: Int) -> String {
        spoken(seconds < 60 ? seconds : Int((Double(seconds) / 60).rounded()) * 60)
    }

    /// For VoiceOver: "40 seconds", "9 minutes", "1 hour 5 minutes".
    static func spoken(_ seconds: Int) -> String {
        func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        if seconds < 60 { return plural(max(0, seconds), "second") }
        let minutes = seconds / 60
        if minutes < 60 { return plural(minutes, "minute") }
        let rest = minutes % 60
        return rest == 0 ? plural(minutes / 60, "hour") : plural(minutes / 60, "hour") + " " + plural(rest, "minute")
    }
}

extension SessionModel {
    /// The entries as the iPhone's chat draws them (ChatRow). Worked out once when the entries,
    /// the receipts or working change, as `rows` is.
    nonisolated static func chat(_ entries: [PhoneEntry], receipts: [PhoneReceipt], working: Bool) -> [ChatRow] {
        // The receipts (code_receipts' entries, which come as notes), by their entry.
        let known = Dictionary(receipts.map { ($0.i, $0) }, uniquingKeysWith: { _, last in last })
        // Where the Mac says a turn ended (each receipt's "after"). Work can go on after it
        // with no message from the owner (a background job's note wakes the session): that
        // starts a turn of its own, so the answer that ended the one before stays out of the
        // fold. (Folded, it showed while it streamed in, then went: 2026-11-12.)
        var ends = Set(receipts.compactMap(\.after))
        for entry in entries where entry.role == .note {
            if let after = (known[entry.i] ?? PhoneReceipt(note: entry))?.after { ends.insert(after) }
        }
        // The turns: each from an owner's message, or from the first step after a turn that
        // ended, to the next. What comes before the first is a turn whose message is on an
        // older page, not held yet. A turn's notes (its receipt) stay with it.
        var turns: [[PhoneEntry]] = []
        var ended = false
        for entry in entries {
            if entry.role == .user || turns.isEmpty || (ended && entry.role != .note) {
                turns.append([entry])
                ended = false
            } else {
                turns[turns.count - 1].append(entry)
            }
            if ends.contains(entry.i) { ended = true }
        }
        // The receipts: each goes with the turn whose entry ended it (its "after"), else with
        // the turn it's in.
        let firstHeld = entries.first?.i ?? 0
        var receiptsOf: [Int: [PhoneReceipt]] = [:]
        var receiptEntries: Set<Int> = []
        for (index, turn) in turns.enumerated() {
            for entry in turn where entry.role == .note {
                guard let receipt = known[entry.i] ?? PhoneReceipt(note: entry) else { continue }
                receiptEntries.insert(entry.i)
                var home = index
                if let after = receipt.after, after >= firstHeld, after < entry.i,
                   let ended = turns.lastIndex(where: { ($0.first?.i ?? .max) <= after }) {
                    home = ended
                }
                receiptsOf[home, default: []].append(receipt)
            }
        }

        var rows: [ChatRow] = []
        func add(_ kind: ChatRow.Kind, _ id: String) {
            rows.append(ChatRow(kind: kind, top: space(before: kind, after: rows.last?.kind), id: id))
        }
        for (index, turn) in turns.enumerated() {
            let live = working && index == turns.count - 1
            var body = ArraySlice(turn)
            let user: PhoneEntry? = body.first?.role == .user ? body.removeFirst() : nil
            if let user { add(.user(user), "u\(user.i)") }
            let said = body.filter { !($0.role == .note && receiptEntries.contains($0.i)) }
            let steps = said.filter { $0.role == .tool }
            // The turn's reply: its last one, once no step comes after it. The ones before go
            // into the fold with the steps.
            let lastStep = said.lastIndex { $0.role == .tool }
            let lastReply = said.lastIndex { $0.role == .assistant }
            let reply: PhoneEntry? = lastReply.flatMap { at in (lastStep.map { at > $0 } ?? true) ? said[at] : nil }
            let folds = !steps.isEmpty
            let start = user?.at ?? said.first?.at
            let end = said.last(where: { $0.at != nil })?.at ?? user?.at
            // What folds: the steps and the words between them, never an answer to the owner.
            func folded(_ entry: PhoneEntry) -> Bool {
                entry.role == .tool || (entry.role == .assistant && entry.i != reply?.i && !answers(entry))
            }
            if folds || live {
                let items = folds ? said.filter(folded) : []
                let work = TurnWork(items: items, steps: steps.count, failed: live ? 0 : unfixedFailures(steps),
                                    start: start, end: end, live: live)
                add(.work(work), user.map { "w\($0.i)" } ?? "w-\(said.first?.i ?? body.first?.i ?? 0)")
            }
            for entry in said {
                switch entry.role {
                case .tool: continue
                case .assistant:
                    if folds, folded(entry) { continue }
                    add(.reply(entry), "r\(entry.i)")
                case .note: add(.note(entry), "n\(entry.i)")
                case .artifact: add(.artifact(entry), "a\(entry.i)")
                case .user: add(.user(entry), "u\(entry.i)")  // (a turn starts at one: not reached)
                }
            }
            for receipt in (receiptsOf[index] ?? []).sorted(by: { $0.i < $1.i }) {
                let seconds = folds ? nil : receipt.seconds ?? TurnTime.seconds(from: start, to: end)
                add(.receipt(TurnReceipt(receipt: receipt, seconds: seconds)), "c\(receipt.i)")
            }
        }
        if rows.isEmpty, working {
            add(.work(TurnWork(items: [], steps: 0, failed: 0, start: nil, end: nil, live: true)), "w-live")
        }
        return rows
    }

    /// Words of Eden's that answer the owner, and so never fold with the steps even when
    /// work goes on after them (a Mac with no receipts can't say where a turn ended): long
    /// words, a question, or a reply's options. A step's narration ("Reading a.swift…") is short.
    nonisolated static func answers(_ entry: PhoneEntry) -> Bool {
        guard entry.role == .assistant else { return false }
        let words = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.count >= 300 || words.hasSuffix("?") || words.contains("Reply options:")
    }

    /// The space above a row, after the one before it (session.css's turn, by its gaps).
    nonisolated static func space(before kind: ChatRow.Kind, after previous: ChatRow.Kind?) -> Double {
        guard let previous else { return 0 }
        if case .work = previous { return 0 }  // (the work line keeps the space below it)
        if case .user = kind { return 26 }  // a new turn: more air above the owner's words
        if case .user = previous { return 14 }
        if case .receipt = kind, case .reply = previous { return 8 }  // the reply, its chip, its line
        return 12
    }

    /// The space above the reply streaming in: where it will be once written, as a reply row.
    nonisolated static func spaceBeforeLiveReply(after previous: ChatRow.Kind?) -> Double {
        space(before: .reply(PhoneEntry(i: 0, role: .assistant, text: "")), after: previous)
    }

    /// The failures the turn ended with: a check (tests, a build, a lint) that failed and that
    /// no later run of the same check passed ("Ran npm test" again), and the turn's last step
    /// when it failed. (A step that failed on the way, a grep that found nothing or a file that
    /// wasn't there, is part of the work: counted, most turns would say "1 failed".)
    nonisolated static func unfixedFailures(_ steps: [PhoneEntry]) -> Int {
        var count = 0
        for (index, step) in steps.enumerated() where step.failedStep {
            if index == steps.count - 1 { count += 1; continue }
            guard step.isCheck else { continue }
            let key = step.stepKey
            if !steps[(index + 1)...].contains(where: { $0.stepKey == key && !$0.failedStep }) { count += 1 }
        }
        return count
    }
}

/// A step in the work list's words and icon.
extension PhoneEntry {
    /// The Mac says a step failed with " (failed)" after its line (companion_api._entry); an
    /// older Mac's ✗ and error lines (stepFailed) count too.
    var failedStep: Bool { stepLine.hasSuffix("(failed)") || stepFailed }

    /// The step as the work list says it: "Read TODO.md" once done, "Running the tests" while
    /// it runs (the Mac words a step as it starts: "Reading TODO.md", describe_tool), without
    /// the " (failed)" its ✗ says and the "…" of one running.
    func stepWords(running: Bool) -> String {
        var line = stepLine
        if line.hasSuffix("(failed)") { line = String(line.dropLast("(failed)".count)).trimmed }
        while line.hasSuffix("…") { line = String(line.dropLast()).trimmed }
        guard !running else { return line }
        let first = line.prefix { !$0.isWhitespace && $0 != ":" }
        if let past = StepWords.past[String(first)] { return past + String(line.dropFirst(first.count)) }
        return line
    }

    /// The same step however it's worded or how it ended: "ran npm test" for "Running npm test
    /// (failed)" and "Ran npm test", "ran the tests" for "Ran the tests: 2 failed".
    var stepKey: String {
        var key = stepWords(running: false).lowercased()
        for cut in [":", " → ", " -> ", " · ", " ("] {
            if let found = key.range(of: cut) { key = String(key[..<found.lowerBound]) }
        }
        return key.trimmed
    }

    /// The step's icon, from its first word (the mockup's: a page, a terminal, a pencil, a phone).
    var stepIcon: String { StepWords.icon(for: stepWords(running: false)) }

    /// A step that checks the work: tests, a build, a lint or a type check.
    var isCheck: Bool {
        let words = " " + stepWords(running: false).lowercased() + " "
        return StepWords.checks.contains { words.contains($0) }
    }
}

enum StepWords {
    /// Words that make a step a check of the work (isCheck).
    static let checks = ["test", "pytest", "jest", "vitest", "xcodebuild", "build", "lint", "tsc ", "typecheck", "type-check",
                         "mypy", "ruff", "eslint", "cargo check", "go vet", "make "]
    /// The Mac's words for a step as it starts, and the work list's once it's done.
    static let past: [String: String] = [
        "Reading": "Read", "Running": "Ran", "Editing": "Edited", "Writing": "Wrote", "Searching": "Searched",
        "Fetching": "Fetched", "Checking": "Checked", "Looking": "Looked", "Listing": "Listed", "Opening": "Opened",
        "Building": "Built", "Testing": "Tested", "Making": "Made", "Creating": "Created", "Fixing": "Fixed",
        "Adding": "Added", "Updating": "Updated", "Removing": "Removed", "Deleting": "Deleted", "Moving": "Moved",
        "Copying": "Copied", "Installing": "Installed", "Starting": "Started", "Stopping": "Stopped",
        "Restarting": "Restarted", "Scanning": "Scanned", "Taking": "Took", "Asking": "Asked", "Planning": "Planned",
        "Launching": "Launched", "Booting": "Booted", "Tapping": "Tapped", "Typing": "Typed", "Clicking": "Clicked",
        "Comparing": "Compared", "Downloading": "Downloaded", "Uploading": "Uploaded", "Committing": "Committed",
        "Pushing": "Pushed", "Pulling": "Pulled", "Merging": "Merged", "Reviewing": "Reviewed", "Exploring": "Explored",
        "Ticking": "Ticked", "Recording": "Recorded", "Finding": "Found", "Loading": "Loaded", "Saving": "Saved",
        "Sending": "Sent", "Setting": "Set", "Using": "Used", "Calling": "Called", "Measuring": "Measured",
        "Drawing": "Drew", "Filming": "Filmed", "Verifying": "Verified", "Formatting": "Formatted",
    ]

    /// SF Symbols for the mockup's step icons, by the step's first word.
    static func icon(for words: String) -> String {
        let first = words.prefix { !$0.isWhitespace && $0 != ":" }.lowercased()
        let lower = words.lowercased()
        if lower.contains("simulator") || lower.contains("iphone") || lower.contains("qr code") { return "iphone" }
        switch first {
        case "read", "reading", "looked", "listed", "opened", "found", "loaded", "fetched": return "doc.text"
        case "searched", "searching", "grep", "glob": return "magnifyingglass"
        case "ran", "running", "bash", "built", "tested", "installed", "started", "stopped", "restarted", "launched", "booted",
             "committed", "pushed", "pulled", "merged": return "apple.terminal"
        case "edited", "editing", "wrote", "writing", "made", "created", "fixed", "added", "updated", "removed", "deleted",
             "moved", "copied", "ticked", "set", "formatted", "edit", "write", "multiedit", "notebookedit": return "pencil.line"
        case "agent": return "person.2"
        case "checked", "verified", "reviewed", "measured", "compared": return "checkmark.seal"
        default: return "gearshape"
        }
    }
}

extension PhoneReceipt {
    /// A receipt known only by its entry's words (one older than those the Mac sends with
    /// receipts?tail): "Proof · Changed 4 files · tests passed (43) · … · risk low: …"
    /// (code_receipts.receipt_text). Its files and tests; no cost (the words don't have it).
    init?(note entry: PhoneEntry) {
        let lead = "Proof · "
        guard entry.role == .note, entry.text.hasPrefix(lead) else { return nil }
        let parts = entry.text.dropFirst(lead.count).components(separatedBy: " · ")
        var files = 0
        if let changed = parts.first, changed.hasPrefix("Changed ") {
            files = Int(changed.dropFirst("Changed ".count).prefix { $0.isNumber }) ?? 0
        }
        let tests = parts.first { $0.hasPrefix("tests ") || $0.hasPrefix("no tests") }
        var risk = "low", why = ""
        if let last = parts.last, last.hasPrefix("risk ") {
            let said = last.dropFirst("risk ".count)
            risk = String(said.prefix { $0.isLetter })
            if let colon = said.firstIndex(of: ":") { why = String(said[said.index(after: colon)...]).trimmed }
        }
        self.init(i: entry.i, text: entry.text, risk: risk, why: why, fileCount: files, rows: [Self.testsRow(words: tests)])
    }

    /// The tests' words in a receipt's text as the receipt's first row says them.
    static func testsRow(words: String?) -> Row {
        guard let words else { return Row(mark: .warn, text: "No tests run") }
        func count() -> Int? {
            guard let open = words.firstIndex(of: "(") else { return nil }
            return Int(words[words.index(after: open)...].prefix { $0.isNumber })
        }
        if words.contains("before its last edits") { return Row(mark: .warn, text: "Tests ran before its last edits") }
        if words.hasPrefix("tests passed") {
            let n = count() ?? 0
            return Row(mark: words.contains("weakened") ? .bad : .good, text: n > 0 ? "\(n) tests passed" : "Tests passed")
        }
        if words.hasPrefix("tests failed") {
            let n = count() ?? 0
            return Row(mark: .bad, text: n > 0 ? "\(n) tests failed" : "Tests failed")
        }
        if words.hasPrefix("tests didn") { return Row(mark: .warn, text: "Tests didn’t finish") }
        if words.hasPrefix("tests not run") { return Row(mark: .warn, text: "Tests not run") }
        if words.hasPrefix("no tests") { return Row(mark: .warn, text: "No tests run") }
        return Row(mark: .warn, text: "Tests ran")
    }

    /// The tests' row (code_receipts puts it first, always).
    var testsRow: Row? { rows.first }
}
