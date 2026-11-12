import Foundation
import Observation
import UIKit

/// A line comment the owner sent from a file's screen (iPhone redesign 6A, 2026-11-11). The
/// Mac takes it as a message to the session (code_api.comment_message) and keeps nothing of
/// it as a comment, so the phone remembers it, for the app's life, to draw it under its line.
struct SentComment: Identifiable, Equatable, Hashable, Sendable, Codable {
    enum State: String, Equatable, Hashable, Sendable, Codable { case sending, sent, failed }

    // (Its one-byte values last: a comment's row holds it, and iOS compares a view's values
    // in memory, padding and all, so a gap between two such values made it look new; see
    // FilePage.)
    let id: UUID
    var path: String
    /// Its line's number in the file (the old file's for a removed line).
    var line: Int
    var at: Date
    /// The line's text, trimmed: it stays under that line only while the line says this.
    var excerpt: String
    var text: String
    var removed: Bool
    var state: State

    init(id: UUID = UUID(), path: String, line: Int, removed: Bool, excerpt: String, text: String, state: State = .sending, at: Date = Date()) {
        self.id = id
        self.path = path
        self.line = line
        self.removed = removed
        self.excerpt = excerpt
        self.text = text
        self.state = state
        self.at = at
    }

    /// Whether it belongs under this line of its file.
    func isOn(_ line: PhoneChanges.Line) -> Bool {
        line.number == self.line && (line.kind == .removed) == removed && line.text.trimmed == excerpt
    }
}

/// The comments the owner sent, by Mac and session (a demo's session 5 isn't a Mac's). Kept
/// on this iPhone (a small file in Application Support) so they're still under their lines
/// after the app is closed; the demo's are never written down. The newest MOST are kept.
@MainActor @Observable
final class LineComments {
    static let shared = LineComments(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appending(path: "edencode-line-comments.json"))

    static let most = 500

    private(set) var byScope: [String: [SentComment]] = [:]
    @ObservationIgnored private let file: URL?
    /// The last write: each waits for the one before (never an older list over a newer).
    @ObservationIgnored private var writing: Task<Void, Never>?

    init(file: URL?) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([String: [SentComment]].self, from: data) {
            // (one still "sending" when the app went away: nobody knows; say it wasn't sent)
            byScope = saved.mapValues { $0.map { var c = $0; if c.state == .sending { c.state = .failed }; return c } }
        }
    }

    static func scope(mac: String, session: Int) -> String { "\(mac)#\(session)" }

    func all(_ scope: String) -> [SentComment] { byScope[scope] ?? [] }

    func add(_ comment: SentComment, to scope: String) {
        byScope[scope, default: []].append(comment)
        save()
    }

    func mark(_ id: UUID, _ state: SentComment.State, in scope: String) {
        guard let index = byScope[scope]?.firstIndex(where: { $0.id == id }) else { return }
        byScope[scope]?[index].state = state
        save()
    }

    /// The newest `most` comments, each session's in the order they were sent.
    nonisolated static func newest(_ all: [String: [SentComment]], most: Int) -> [String: [SentComment]] {
        let flat = all.flatMap { scope, list in list.map { (scope, $0) } }
        guard flat.count > most else { return all }
        var out: [String: [SentComment]] = [:]
        for (scope, comment) in flat.sorted(by: { $0.1.at > $1.1.at }).prefix(most) {
            out[scope, default: []].append(comment)
        }
        return out.mapValues { $0.sorted { $0.at < $1.at } }
    }

    /// For tests: once what was sent is written down.
    func written() async { await writing?.value }

    /// For tests: none sent.
    func reset() {
        byScope = [:]
        save()
    }

    /// Written off the main thread; a demo's scope (an .invalid Mac) never is.
    private func save() {
        guard let file else { return }
        let kept = Self.newest(byScope.filter { !$0.key.contains(".invalid") }, most: Self.most)
        let previous = writing
        writing = Task.detached(priority: .utility) {
            await previous?.value
            guard let data = try? JSONEncoder().encode(kept) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }
}

/// What a file's row and its screen say about it: the dot (reviewed or not: every change in
/// it kept), and its state in words ("2 changes to review · 1 comment", "Kept", "New file ·
/// Kept"). The dot means reviewed, never git's status; a new file is said in words.
struct FileState: Equatable {
    enum Dot: Equatable { case toReview, reviewed, none }

    var dot: Dot
    /// "New file" (said before the rest), or "".
    var lead: String
    /// "2 changes to review", "Kept", "A binary file changed"…
    var words: String
    /// "1 comment", or "".
    var comments: String

    init(_ file: PhoneChanges.File, comments: Int = 0) {
        lead = file.isNew ? "New file" : ""
        self.comments = comments == 0 ? "" : "\(comments) comment\(comments == 1 ? "" : "s")"
        if file.hunks.isEmpty {
            dot = .none
            words = file.sensitive ? "Lines withheld" : file.binary ? "A binary file" : file.omitted ? "Too big to show here" : "No lines to show"
        } else if file.toReview == 0 {
            dot = .reviewed
            words = "Kept"
        } else {
            dot = .toReview
            words = "\(file.toReview) change\(file.toReview == 1 ? "" : "s") to review"
        }
    }

    /// All of it in one line, for VoiceOver and the file screen's title.
    var line: String { [lead, words, comments].filter { !$0.isEmpty }.joined(separator: " · ") }
}

/// One row of a file's screen, top to bottom (the 06-changes-a-2 mockup): a note, a change's
/// header, its numbered lines with the owner's comments under theirs, Keep and Undo (or
/// Kept), and between two changes the unchanged lines, folded until asked for.
enum DiffRow: Identifiable, Equatable {
    case note(key: String, text: String)
    /// "1200 more lines on your Mac." under a change the Mac cut short (the words are made by
    /// the row: an interpolated string would be new storage each time, see ChangesSharing).
    case cut(hunk: String, count: Int)
    case header(hunk: String, title: String, line: Int)
    case line(hunk: String, line: PhoneChanges.Line, commented: Bool)
    case comment(SentComment)
    case actions(hunk: String, n: Int, hint: Bool)
    case kept(hunk: String, n: Int)
    /// count unchanged lines from the new file's line start on.
    case fold(start: Int, count: Int)

    static func cutWords(_ count: Int) -> String { "\(count) more line\(count == 1 ? "" : "s") on your Mac." }

    var id: String {
        switch self {
        case .note(let key, _): "n:\(key)"
        case .cut(let hunk, _): "n:\(hunk)"
        case .header(let hunk, _, _): "h:\(hunk)"
        case .line(let hunk, let line, _): hunk.isEmpty ? "u:\(line.number)" : "l:\(hunk):\(line.index)"
        case .comment(let comment): "c:\(comment.id.uuidString)"
        case .actions(let hunk, _, _): "a:\(hunk)"
        case .kept(let hunk, _): "k:\(hunk)"
        case .fold(let start, _): "f:\(start)"
        }
    }
}

enum DiffRows {
    /// A file's rows. comments: those sent on this file; opened: the unchanged lines asked
    /// for, by the new file's line they start at.
    static func rows(_ file: PhoneChanges.File, comments: [SentComment] = [], opened: [Int: [String]] = [:]) -> [DiffRow] {
        var out: [DiffRow] = []
        if file.sensitive {
            out.append(.note(key: "file", text: "Credentials: changed, lines withheld."))
        } else if file.binary {
            out.append(.note(key: "file", text: "A binary file changed."))
        } else if file.omitted && file.hunks.isEmpty {
            out.append(.note(key: "file", text: "Too big to show here: open it on your Mac."))
        }
        let hinted = file.hunks.first { !$0.kept }?.id
        var previous: PhoneChanges.Hunk?
        for hunk in file.hunks {
            if let previous { out += between(from: previous.newEnd, to: hunk.newStart, comments: comments, opened: opened) }
            out.append(.header(hunk: hunk.id, title: hunk.title, line: hunk.newStart))
            for line in hunk.lines {
                let mine = comments.filter { $0.isOn(line) }
                out.append(.line(hunk: hunk.id, line: line, commented: !mine.isEmpty))
                out += mine.map { .comment($0) }
            }
            if hunk.cut > 0 { out.append(.cut(hunk: hunk.id, count: hunk.cut)) }
            out.append(hunk.kept ? .kept(hunk: hunk.id, n: hunk.n) : .actions(hunk: hunk.id, n: hunk.n, hint: hunk.id == hinted))
            previous = hunk
        }
        return out
    }

    /// The unchanged lines start..<end: those opened, then a fold for the rest.
    private static func between(from start: Int, to end: Int, comments: [SentComment], opened: [Int: [String]]) -> [DiffRow] {
        var out: [DiffRow] = []
        var at = start
        while at < end, let lines = opened[at], !lines.isEmpty {
            for text in lines.prefix(end - at) {
                let line = PhoneChanges.Line(index: -at, kind: .context, text: text, number: at)
                let mine = comments.filter { $0.isOn(line) }
                out.append(.line(hunk: "", line: line, commented: !mine.isEmpty))
                out += mine.map { .comment($0) }
                at += 1
            }
        }
        if at < end { out.append(.fold(start: at, count: end - at)) }
        return out
    }
}

/// The line a comment is being written on (its sheet is open).
struct LineTarget: Identifiable, Equatable {
    var path: String
    var line: PhoneChanges.Line
    var id: String { "\(path):\(line.index):\(line.number)" }
}

/// One session's Changes, shared by the list of files and each file's screen (iPhone redesign
/// 6A): the view (this turn or the whole session), its receipt, Keep and Undo, Discard (Undo
/// all), line comments, Commit and Create PR. Everything goes through the Mac, as today's
/// Changes screen did; only the comments are remembered here (LineComments).
@MainActor @Observable
final class ChangesModel {
    let id: Int
    /// The app's store (its backend, the Mac this is on): the screen attaches it.
    @ObservationIgnored private weak var store: EdenCodeStore?
    var view = "turn"
    private(set) var changes: PhoneChanges?
    private(set) var receipt: PhoneReceipt?
    var problem: String?
    /// What the Mac said last ("Undid 1 change.", "Committed 3f2a9c1: …"), for a moment.
    var said: String?
    private(set) var busy = false
    /// Files fetched alone, with their lines (the view listed them without: too big).
    private(set) var whole: [String: PhoneChanges.File] = [:]
    /// The unchanged lines opened in each file, by the line they start at.
    private(set) var opened: [String: [Int: [String]]] = [:]
    /// The folds being fetched now ("path:start").
    private(set) var opening: Set<String> = []
    /// The line whose comment sheet is open (a tap on a line in a file's screen). Kept here,
    /// not in the screen, so a row needs nothing but the model to open it.
    var commenting: LineTarget?
    /// Rows made so far on each file's page, past the first FilePage.page: a long file's come a
    /// page at a time as it's read down. (Here, not in the page's @State: see FilePage.)
    private(set) var moreRows: [String: Int] = [:]
    /// The view the files fetched alone and the folds opened belong to.
    @ObservationIgnored private var loadedView = ""

    init(id: Int) {
        self.id = id
    }

    func attach(_ store: EdenCodeStore) {
        if self.store !== store { self.store = store }
    }

    /// Another Mac than the store's, for the tests (an older one).
    @ObservationIgnored var backendForTests: (any CodeBackend)?
    private var backend: (any CodeBackend)? { backendForTests ?? store?.backend }

    private var scope: String {
        LineComments.scope(mac: store?.current?.baseURL.absoluteString ?? "", session: id)
    }

    /// The comments sent on this session's files.
    var comments: [SentComment] { LineComments.shared.all(scope) }

    /// A file's comments: the same array until they change, so a page that shows them holds
    /// the same storage each time and isn't drawn again for nothing (see ChangesSharing).
    func comments(on path: String) -> [SentComment] {
        let all = comments
        if all != commentsSeen {
            commentsSeen = all
            commentsByPath = Dictionary(grouping: all, by: \.path)
        }
        return commentsByPath[path] ?? []
    }

    @ObservationIgnored private var commentsSeen: [SentComment] = []
    @ObservationIgnored private var commentsByPath: [String: [SentComment]] = [:]

    var files: [PhoneChanges.File] { changes?.files ?? [] }

    /// A file as its screen shows it: with its lines when the view had none and they came.
    func shown(_ file: PhoneChanges.File) -> PhoneChanges.File { whole[file.path] ?? file }

    var unkept: [String] { changes?.unkeptHunks ?? [] }

    func load() async {
        guard let backend = backend else { return }
        do {
            let asked = view
            async let found = backend.changes(id: id, view: asked)
            async let receipts = try? backend.receipts(id: id)
            let changes = try await found
            if asked != loadedView {
                // Another view's files fetched alone and folds opened aren't this one's.
                whole = [:]
                opened = [:]
                loadedView = asked
            }
            set(changes)
            let last = await receipts?.receipts.last
            if last != receipt { receipt = last }
            if problem != nil { problem = nil }
            await refreshWhole()
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    private func set(_ found: PhoneChanges) {
        // What didn't change keeps the values the screen already has (ChangesSharing): a Keep
        // brings every file back new, and iOS compares a page or a row by the bytes it holds,
        // so each one was drawn again (86 rows for one Keep). Written only when it's news.
        let found = changes.map { ChangesSharing.share(found, with: $0) } ?? found
        if found != changes { changes = found }
        // Only files the view still lists without their lines keep theirs. (Written only when
        // that changes anything: a write is news to every screen that reads it, even the same.)
        let left = whole.filter { path, _ in found.files.contains { $0.path == path && $0.omitted } }
        if left.count != whole.count { whole = left }
    }

    /// The files fetched alone, again (a Keep or an Undo changed them).
    private func refreshWhole() async {
        guard let backend = backend else { return }
        for path in whole.keys {
            if let found = try? await backend.changedFile(id: id, view: view, path: path) {
                let shared = whole[path].map { ChangesSharing.share(found, with: $0) } ?? found
                if shared != whole[path] { whole[path] = shared }
            }
        }
    }

    /// Keep (or un-keep) and Undo, on one change or several; Discard is Undo on every change
    /// not kept.
    func act(_ hunks: [String], _ action: String) async {
        guard let backend = backend, !hunks.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let result = try await backend.hunk(id: id, hunks: hunks, action: action, view: view)
            if let found = result.changes { set(found) }
            // An undo moves the lines under it: the folds opened close again.
            if action == "undo" { opened = [:] }
            await refreshWhole()
            said = result.said.isEmpty ? nil : result.said
            let spoken = action == "undo" ? (result.said.isEmpty ? "Undone" : result.said) : action == "keep" ? "Kept" : "Not kept"
            UIAccessibility.post(notification: .announcement, argument: spoken)
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    func keep(_ hunk: String, kept: Bool) async { await act([hunk], kept ? "unkeep" : "keep") }
    func undo(_ hunk: String) async { await act([hunk], "undo") }
    func discard() async { await act(unkept, "undo") }

    /// Mark a file reviewed: keeps every change in it not kept yet (its dot goes green).
    func markReviewed(_ path: String) async {
        guard let file = files.first(where: { $0.path == path }) else { return }
        await act(shown(file).hunks.filter { !$0.kept }.map(\.id), "keep")
    }

    /// A comment on a line: drawn under it at once, sent to the session as the Mac's Changes
    /// pane sends them.
    func comment(path: String, line: PhoneChanges.Line, text: String) async {
        let text = text.trimmed
        guard let backend = backend, !text.isEmpty else { return }
        let sent = SentComment(path: path, line: line.number, removed: line.kind == .removed, excerpt: line.text.trimmed, text: text)
        let scope = scope
        LineComments.shared.add(sent, to: scope)
        let comment = PhoneComment(path: path, line: line.number, side: line.kind == .removed ? "o" : nil, excerpt: line.text.trimmed, text: text)
        do {
            let answer = try await backend.comment(id: id, comments: [comment])
            LineComments.shared.mark(sent.id, answer.ok ? .sent : .failed, in: scope)
            UIAccessibility.post(notification: .announcement, argument: answer.ok ? "Sent to the session" : "Not sent")
        } catch {
            LineComments.shared.mark(sent.id, .failed, in: scope)
            problem = EdenCodeProblem.describe(error)
        }
    }

    /// The lines of a file the view listed without them.
    func fetchWhole(_ file: PhoneChanges.File) async {
        guard file.omitted, whole[file.path] == nil, let backend = backend else { return }
        do {
            if let found = try await backend.changedFile(id: id, view: view, path: file.path) { whole[file.path] = found }
        } catch JarvisError.unsupported {
            // (an older Mac: the note says to open it there)
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    /// Opens a fold: the unchanged lines from start on (at most 200 at once, as the Mac
    /// sends them).
    func open(path: String, start: Int, count: Int) async {
        let key = "\(path):\(start)"
        guard let backend = backend, !opening.contains(key) else { return }
        opening.insert(key)
        defer { opening.remove(key) }
        do {
            let lines = try await backend.unchangedLines(id: id, path: path, start: start, end: start + min(count, 200) - 1)
            if let lines, !lines.isEmpty {
                opened[path, default: [:]][start] = lines
            } else {
                said = "Your Mac didn’t send those lines."
            }
        } catch JarvisError.rejected(let why) where why.contains("not something the phone can do") {
            said = "Eden Code on your Mac can’t show these lines yet: update it there."
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    /// This fold's lines are being fetched now.
    func isOpening(path: String, start: Int) -> Bool { opening.contains("\(path):\(start)") }

    /// How many of a file's rows its page makes.
    func rowsMade(_ path: String) -> Int { moreRows[path] ?? FilePage.page }

    /// The next page of a file's rows (its last one neared the screen with `shown` made).
    func makeMoreRows(_ path: String, than shown: Int) {
        if rowsMade(path) <= shown { moreRows[path] = shown + FilePage.page }
    }

    /// A commit message written for the session's changes (nothing is staged or committed).
    func writeMessage() async -> String? {
        guard let backend = backend else { return nil }
        do {
            let answer = try await backend.commitMessage(id: id, view: view)
            if answer.message.isEmpty { said = answer.said.isEmpty ? "Couldn’t write a message." : answer.said }
            return answer.message.isEmpty ? nil : answer.message
        } catch JarvisError.unsupported {
            said = Self.updateTheMac
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
        return nil
    }

    /// Commits the session's changes; true once it's committed (or waiting on its card).
    func commit(message: String) async -> Bool {
        guard let backend = backend, !message.trimmed.isEmpty, !busy else { return false }
        busy = true
        defer { busy = false }
        do {
            let answer = try await backend.commit(id: id, message: message, view: view)
            said = answer.said.isEmpty ? (answer.ok ? "Committed." : "Not committed.") : answer.said
            UIAccessibility.post(notification: .announcement, argument: said ?? "")
            if answer.ok && !answer.waiting { await load() }
            return answer.ok
        } catch JarvisError.unsupported {
            said = Self.updateTheMac
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
        return false
    }

    static let updateTheMac = "Eden Code on your Mac can’t commit from here yet: update it there."

    /// Create PR: drafted on the Mac and opened as a draft pull request.
    func createPullRequest() async {
        guard let backend = backend, !busy else { return }
        busy = true
        said = "Writing the pull request…"
        defer { busy = false }
        do {
            let result = try await backend.openPullRequest(id: id)
            said = result.said
            UIAccessibility.post(notification: .announcement, argument: result.said)
        } catch {
            said = nil
            problem = EdenCodeProblem.describe(error)
        }
    }
}

/// A new answer's files with what didn't change taken from the old one: a file that's the same
/// is the old file; in one that changed, its path and each change that's the same are the old
/// ones, and a change kept or not keeps its id, title and lines (Hunk.share).
///
/// Why: iOS draws a page or a row again unless what it holds is the same in memory, byte for
/// byte; it doesn't ask their ==, and a string or an array decoded again is new storage even
/// when it says the same (measured on iOS 27, 2026-11-11: a Keep drew 86 rows). The same
/// storage: only the rows that show what changed (a Keep's Kept, the hint that moved on) are
/// drawn again.
enum ChangesSharing {
    static func share(_ new: PhoneChanges, with old: PhoneChanges) -> PhoneChanges {
        var out = new
        let before = Dictionary(old.files.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        out.files = new.files.map { file in before[file.path].map { share(file, with: $0) } ?? file }
        if out.files == old.files { out.files = old.files }
        return out
    }

    static func share(_ new: PhoneChanges.File, with old: PhoneChanges.File) -> PhoneChanges.File {
        if new == old { return old }
        var out = new
        if out.path == old.path { out.path = old.path }
        let before = Dictionary(old.hunks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        out.hunks = new.hunks.map { hunk in
            guard let was = before[hunk.id] else { return hunk }
            if was == hunk { return was }
            var mixed = hunk
            mixed.share(with: was)
            return mixed
        }
        if out.hunks == old.hunks { out.hunks = old.hunks }
        return out
    }
}
