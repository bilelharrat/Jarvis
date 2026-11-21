import Foundation

/// Everything Eden Code asks the Mac, as one protocol: the live Mac (JarvisAPI, pinned TLS,
/// straight or through the relay) and the demo (DemoBackend) both answer it,
/// so every screen can be shown, and tested, without a Mac.
protocol CodeBackend: Sendable {
    func home() async throws -> PhoneHome
    func options() async throws -> PhoneOptions
    /// The long poll (docs/eden-code-phone.md): answers at once when there is anything new.
    func session(id: Int, after: Int, seen: Int, v: String, wait: Int) async throws -> PhoneView
    /// The same, newest first (code_phone.view's tail): with after 0 the newest `tail` entries,
    /// with `before` the `tail` entries older than that one. A Mac that doesn't know tail
    /// answers as session() does (its answer has no `before`).
    func session(id: Int, after: Int, seen: Int, v: String, wait: Int, tail: Int, before: Int) async throws -> PhoneView
    func send(id: Int, text: String) async throws -> PhoneOK
    /// A message with pictures: the companion's /api/code/send, which takes them (the phone
    /// page's /send is text only).
    func send(id: Int, text: String, pictures: [CodeAttachment]) async throws -> PhoneOK
    /// A message with videos and documents uploaded first (upload(...)): their Mac paths in
    /// `files` (the companion's /api/code/send). Text may be empty when there are files.
    func send(id: Int, text: String, pictures: [CodeAttachment], files: [String]) async throws -> PhoneOK
    /// One piece of a video or big document (POST /api/code/upload, at most 4 MiB): see
    /// ChunkedUpload for the order and the resume.
    func upload(name: String, size: Int, offset: Int, piece: Data, upload: String?) async throws -> UploadReply
    func steer(id: Int, text: String) async throws -> PhoneOK
    func stop(id: Int) async throws -> PhoneOK
    func answer(card: String, choice: String, feedback: String?) async throws -> PhoneOK
    func setMode(id: Int, mode: String) async throws -> PhoneOK
    func setModel(id: Int, ref: String) async throws -> PhoneOK
    /// The session's Claude account, as the Mac's model menu sets it (POST /account): an
    /// account's id ("" for Claude Code's own), or nil for Automatic. Messages held by the
    /// weekly stop go on the account picked.
    func setAccount(id: Int, account: String?) async throws -> PhoneAccountReply
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?) async throws -> PhoneOK
    /// The same at an effort (one of PhoneOptions.efforts; nil: the Mac's own default).
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?) async throws -> PhoneOK
    /// The same with videos and documents uploaded first (their Mac paths: the companion's
    /// /api/code/new, which takes them).
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?, files: [String]) async throws -> PhoneOK
    /// Archives a session (archived false: brings it back), as the Mac window's sidebar does:
    /// off the lists, kept (the iPhone's list swipes a row left for it).
    func archive(id: Int, archived: Bool) async throws -> PhoneOK
    func land(id: Int) async throws -> PhoneOK
    func discard(id: Int) async throws -> PhoneOK
    func unpin() async throws -> PhoneOK
    func changes(id: Int, view: String) async throws -> PhoneChanges
    func hunk(id: Int, hunks: [String], action: String, view: String) async throws -> PhoneHunkResult
    func comment(id: Int, comments: [PhoneComment]) async throws -> PhoneOK
    func receipts(id: Int) async throws -> PhoneReceipts
    /// One file of a view with its lines, which the view listed without them (too big).
    func changedFile(id: Int, view: String, path: String) async throws -> PhoneChanges.File?
    /// Commits the session's own changes in this view ("turn": its latest turn's) with this
    /// message (POST /commit).
    func commit(id: Int, message: String, view: String) async throws -> PhoneCommitResult
    /// A commit message written for those changes; nothing is committed or staged.
    func commitMessage(id: Int, view: String) async throws -> PhoneCommitResult
    func todos() async throws -> PhoneTodos
    func startTodo(card: String) async throws -> PhoneOK
    func usage() async throws -> PhoneUsage
    /// The window's own pull request actions (the companion's /api/code/action: pr_draft, pr_open).
    func openPullRequest(id: Int) async throws -> PhoneOK
    /// One of the Mac window's own session actions (companion_code.ACTIONS: files, file, git,
    /// stage, commit, push, branch, pr, effort, rename, commands, command, rewind, undo…), as
    /// the iPad's panes use them; the result carries the events the Mac answered with.
    func action(_ name: String, session: Int?, fields: [String: JSONValue], timeout: TimeInterval) async throws -> CodeActionResult
    /// The session's terminal on the Mac (the iPad's, /api/code/phone/term/*): open it, read
    /// its output after a byte (a long poll), type, resize, let it go.
    func termOpen(id: Int) async throws -> PhoneTermOpened
    func termRead(term: String, after: Int, wait: Int) async throws -> PhoneTermChunk
    func termWrite(term: String, data: String) async throws
    func termResize(term: String, cols: Int, rows: Int) async throws
    func termClose(term: String) async throws
    /// Each session's Live Activity state as the Mac pushes it (companion_live), with the
    /// owner's words in plain: GET /api/code/phone/live?ids. Keyed "code:<id>".
    func liveStates(ids: [Int]) async throws -> [String: PhoneLiveState]
}

/// One session's Live Activity state from the Mac (its content state, the words in plain,
/// and whether it's over: then it ends with its receipt).
struct PhoneLiveState: Decodable, Sendable, Equatable {
    var state: JarvisActivityAttributes.ContentState
    var ended: Bool

    init(state: JarvisActivityAttributes.ContentState, ended: Bool = false) {
        self.state = state
        self.ended = ended
    }

    private enum Key: String, CodingKey { case ended }

    init(from decoder: Decoder) throws {
        state = try JarvisActivityAttributes.ContentState(from: decoder)
        ended = try decoder.container(keyedBy: Key.self).flag(.ended) ?? false
    }
}

/// GET /api/code/phone/live's answer: `{states: {"code:3": {...}}}`; a state that can't be
/// read is left out.
struct PhoneLiveStates: Decodable, Sendable {
    var states: [String: PhoneLiveState]

    private enum Key: String, CodingKey { case states }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        var found: [String: PhoneLiveState] = [:]
        if let items = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: .states) {
            for key in items.allKeys {
                if let item = try? items.decode(PhoneLiveState.self, forKey: key) { found[key.stringValue] = item }
            }
        }
        states = found
    }
}

struct PhoneTermOpened: Decodable, Sendable, Equatable {
    var term: String
    var next: Int
    var folder: String?
}

struct PhoneTermChunk: Decodable, Sendable, Equatable {
    var data: String
    var next: Int
    var dropped: Bool
    var exited: Bool

    var bytes: Data { Data(base64Encoded: data) ?? Data() }
}

extension CodeBackend {
    /// A backend without pages answers as an older Mac does: from `after`, oldest first.
    func session(id: Int, after: Int, seen: Int, v: String, wait: Int, tail: Int, before: Int) async throws -> PhoneView {
        try await session(id: id, after: after, seen: seen, v: v, wait: wait)
    }

    func action(_ name: String, session: Int?, _ fields: [String: JSONValue] = [:], timeout: TimeInterval = 45) async throws -> CodeActionResult {
        try await action(name, session: session, fields: fields, timeout: timeout)
    }

    /// A backend that takes no effort starts it at the Mac's own default.
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?) async throws -> PhoneOK {
        try await newSession(directory: directory, prompt: prompt, mode: mode, model: model, isolated: isolated)
    }

    /// A backend that takes no files: a message without any goes as before.
    func send(id: Int, text: String, pictures: [CodeAttachment], files: [String]) async throws -> PhoneOK {
        guard files.isEmpty else { throw JarvisError.unsupported }
        return pictures.isEmpty ? try await send(id: id, text: text) : try await send(id: id, text: text, pictures: pictures)
    }

    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?, files: [String]) async throws -> PhoneOK {
        guard files.isEmpty else { throw JarvisError.unsupported }
        return try await newSession(directory: directory, prompt: prompt, mode: mode, model: model, isolated: isolated, effort: effort)
    }

    /// (An older Mac, without /api/code/upload.)
    func upload(name: String, size: Int, offset: Int, piece: Data, upload: String?) async throws -> UploadReply {
        throw JarvisError.unsupported
    }

    /// Through the Mac window's own command (companion_code's "meta" action), as a Mac
    /// without the phone's archive route takes it.
    func archive(id: Int, archived: Bool) async throws -> PhoneOK {
        let result = try await action("meta", session: id, ["archived": .bool(archived)], timeout: 15)
        return PhoneOK(ok: result.ok, said: result.said)
    }

    // (A backend without them, as an older Mac: a 404's "not on your Mac yet".)
    func changedFile(id: Int, view: String, path: String) async throws -> PhoneChanges.File? { throw JarvisError.unsupported }
    func commit(id: Int, message: String, view: String) async throws -> PhoneCommitResult { throw JarvisError.unsupported }
    func commitMessage(id: Int, view: String) async throws -> PhoneCommitResult { throw JarvisError.unsupported }

    /// The unchanged lines start...end of a file (the Mac's code_lines, at most 200 at once),
    /// for a fold between two changes; nil when the Mac can't say (an older Mac, a file
    /// outside the session's folder, credentials).
    func unchangedLines(id: Int, path: String, start: Int, end: Int) async throws -> [String]? {
        let result = try await action("lines", session: id, ["path": .string(path), "start": .int(start), "end": .int(end)], timeout: 20)
        return result["code_lines"]?["lines"]?.arrayValue?.compactMap(\.stringValue)
    }

    /// A backend without Live Activity states (an older Mac answers 404): none.
    func liveStates(ids: [Int]) async throws -> [String: PhoneLiveState] { [:] }

    /// (A Mac from before 2026-11-20 has no /account: "not on your Mac yet".)
    func setAccount(id: Int, account: String?) async throws -> PhoneAccountReply { throw JarvisError.unsupported }
}

/// Create PR from the phone: the Mac drafts the title and description (its pr_draft, the
/// window's own), then opens it as a draft pull request (pr_open). The draft comes inside
/// the pr_draft event as {key, draft: {title, body, base…}, note} (code_pr._emit_draft).
enum PullRequestDraft {
    /// The draft's title and body, or the note saying why there's none.
    static func read(_ result: CodeActionResult) -> (title: String, body: String, note: String) {
        let event = result["code_pr_draft"]
        let draft = event?["draft"]
        // (an answer with the fields at the top, as the first phone build read it)
        let title = draft?["title"]?.stringValue ?? event?["title"]?.stringValue ?? ""
        let body = draft?["body"]?.stringValue ?? event?["body"]?.stringValue ?? ""
        let note = event?["note"]?.stringValue ?? ""
        return (title, body, note.isEmpty ? result.said : note)
    }
}

/// The Mac's /api/code/phone/* calls on the pinned companion connection.
struct LiveBackend: CodeBackend {
    let api: JarvisAPI

    private static let decoder = JSONDecoder()

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:], timeout: TimeInterval = 15) async throws -> T {
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let data = try await api.request("api/code/phone/\(path)", query: items, timeout: timeout)
        return try Self.decode(T.self, data)
    }

    private func post<T: Decodable>(_ path: String, _ body: JSONValue, timeout: TimeInterval = 20) async throws -> T {
        let data = try await api.request("api/code/phone/\(path)", body: try body.encoded(), timeout: timeout)
        return try Self.decode(T.self, data)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw JarvisError.notJarvis
        }
    }

    func home() async throws -> PhoneHome { try await get("home") }
    func options() async throws -> PhoneOptions { try await get("options", timeout: 20) }

    func session(id: Int, after: Int, seen: Int, v: String, wait: Int) async throws -> PhoneView {
        try await get("session", ["id": String(id), "after": String(after), "seen": String(seen), "v": v, "wait": String(wait)],
                      timeout: TimeInterval(wait) + 15)
    }

    func session(id: Int, after: Int, seen: Int, v: String, wait: Int, tail: Int, before: Int) async throws -> PhoneView {
        var query = ["id": String(id), "after": String(after), "seen": String(seen), "v": v, "wait": String(wait)]
        if tail > 0 { query["tail"] = String(tail) }
        if before > 0 { query["before"] = String(before) }
        return try await get("session", query, timeout: TimeInterval(wait) + 15)
    }

    func send(id: Int, text: String) async throws -> PhoneOK { try await post("send", ["id": .int(id), "text": .string(text)]) }
    func send(id: Int, text: String, pictures: [CodeAttachment]) async throws -> PhoneOK {
        PhoneOK(ok: try await api.codeSend(id: id, text: text, attachments: pictures, steer: nil))
    }
    func send(id: Int, text: String, pictures: [CodeAttachment], files: [String]) async throws -> PhoneOK {
        guard !files.isEmpty || !pictures.isEmpty else { return try await send(id: id, text: text) }
        return PhoneOK(ok: try await api.codeSend(id: id, text: text, attachments: pictures, steer: nil, files: files))
    }

    func upload(name: String, size: Int, offset: Int, piece: Data, upload: String?) async throws -> UploadReply {
        try UploadReply(try await api.codeUpload(name: name, size: size, offset: offset, piece: piece, upload: upload))
    }

    func steer(id: Int, text: String) async throws -> PhoneOK { try await post("steer", ["id": .int(id), "text": .string(text)]) }
    func stop(id: Int) async throws -> PhoneOK { try await post("stop", ["id": .int(id)]) }

    func answer(card: String, choice: String, feedback: String?) async throws -> PhoneOK {
        try await post("answer", .object(dropping: ["approval": .string(card), "choice": .string(choice),
                                                     "feedback": feedback.flatMap { $0.trimmed.isEmpty ? nil : .string($0) }]))
    }

    func setMode(id: Int, mode: String) async throws -> PhoneOK { try await post("mode", ["id": .int(id), "mode": .string(mode)]) }
    func setModel(id: Int, ref: String) async throws -> PhoneOK { try await post("model", ["id": .int(id), "ref": .string(ref)], timeout: 30) }
    func setAccount(id: Int, account: String?) async throws -> PhoneAccountReply {
        try await post("account", ["id": .int(id), "account": account.map { .string($0) } ?? .null], timeout: 30)
    }

    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?) async throws -> PhoneOK {
        try await newSession(directory: directory, prompt: prompt, mode: mode, model: model, isolated: isolated, effort: nil)
    }

    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?) async throws -> PhoneOK {
        try await post("new", .object(dropping: [
            "directory": .string(directory), "prompt": .string(prompt), "mode": .string(mode),
            "model": model.flatMap { $0.isEmpty ? nil : .string($0) }, "isolated": isolated.map { .bool($0) },
            "effort": effort.flatMap { $0.isEmpty ? nil : .string($0) },
        ]), timeout: 60)
    }

    /// With files, the companion's /api/code/new (the phone's /new takes none).
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?, files: [String]) async throws -> PhoneOK {
        guard !files.isEmpty else {
            return try await newSession(directory: directory, prompt: prompt, mode: mode, model: model, isolated: isolated, effort: effort)
        }
        let id = try await api.codeNew(prompt: prompt, project: directory, model: model, mode: mode, effort: effort,
                                       isolated: isolated, attachments: [], files: files)
        return PhoneOK(ok: true, id: id)
    }

    /// The phone's archive route; a Mac from before it (404) takes the window's own command.
    func archive(id: Int, archived: Bool) async throws -> PhoneOK {
        do {
            return try await post("archive", ["id": .int(id), "archived": .bool(archived)])
        } catch JarvisError.unsupported {
            let result = try await action("meta", session: id, fields: ["archived": .bool(archived)], timeout: 15)
            return PhoneOK(ok: result.ok, said: result.said)
        }
    }

    func land(id: Int) async throws -> PhoneOK { try await post("land", ["id": .int(id)], timeout: 60) }
    func discard(id: Int) async throws -> PhoneOK { try await post("discard", ["id": .int(id)], timeout: 60) }
    func unpin() async throws -> PhoneOK { try await post("unpin", [:]) }
    func changes(id: Int, view: String) async throws -> PhoneChanges { try await get("changes", ["id": String(id), "view": view], timeout: 30) }

    func hunk(id: Int, hunks: [String], action: String, view: String) async throws -> PhoneHunkResult {
        try await post("hunk", ["id": .int(id), "hunks": .array(hunks.map { .string($0) }), "action": .string(action), "view": .string(view)], timeout: 45)
    }

    func comment(id: Int, comments: [PhoneComment]) async throws -> PhoneOK {
        try await post("comments", ["id": .int(id), "comments": .array(comments.map(\.json))])
    }

    /// The newest turns' receipts: the iPhone's chat puts each under its turn (a session opens
    /// on its newest 100 entries, about as many turns as these).
    func receipts(id: Int) async throws -> PhoneReceipts { try await get("receipts", ["id": String(id), "tail": "12"]) }

    func changedFile(id: Int, view: String, path: String) async throws -> PhoneChanges.File? {
        let found: PhoneChangedFile = try await get("changes", ["id": String(id), "view": view, "path": path], timeout: 45)
        return found.file
    }

    func commit(id: Int, message: String, view: String) async throws -> PhoneCommitResult {
        try await post("commit", ["id": .int(id), "message": .string(message), "view": .string(view)], timeout: 60)
    }

    func commitMessage(id: Int, view: String) async throws -> PhoneCommitResult {
        try await post("commit", ["id": .int(id), "write": .bool(true), "view": .string(view)], timeout: 100)
    }

    func todos() async throws -> PhoneTodos { try await get("todos") }
    func startTodo(card: String) async throws -> PhoneOK { try await post("todo_start", ["card": .string(card)], timeout: 60) }
    func usage() async throws -> PhoneUsage { try await get("usage") }

    func liveStates(ids: [Int]) async throws -> [String: PhoneLiveState] {
        guard !ids.isEmpty else { return [:] }
        let found: PhoneLiveStates = try await get("live", ["ids": ids.map(String.init).joined(separator: ",")], timeout: 10)
        return found.states
    }

    func openPullRequest(id: Int) async throws -> PhoneOK {
        // (It read the title from the event itself, where there is none: every Create PR said
        // it couldn't write the description, 2026-11-11.)
        let (title, body, note) = PullRequestDraft.read(try await api.codeAction("pr_draft", session: id, timeout: 150))
        guard !title.isEmpty else {
            return PhoneOK(ok: false, said: note.isEmpty ? "Couldn’t write the pull request’s description." : note)
        }
        let opened = try await api.codeAction("pr_open", session: id, ["title": .string(title), "body": .string(body), "draft": .bool(true)], timeout: 150)
        return PhoneOK(ok: opened.ok, said: opened.said.isEmpty ? "Opened a draft pull request." : opened.said)
    }

    func action(_ name: String, session: Int?, fields: [String: JSONValue], timeout: TimeInterval) async throws -> CodeActionResult {
        try await api.codeAction(name, session: session, fields, timeout: timeout)
    }

    func termOpen(id: Int) async throws -> PhoneTermOpened {
        try await post("term/open", ["id": .int(id)], timeout: 20)
    }

    func termRead(term: String, after: Int, wait: Int) async throws -> PhoneTermChunk {
        try await get("term/read", ["term": term, "after": String(after), "wait": String(wait)], timeout: TimeInterval(wait + 15))
    }

    func termWrite(term: String, data: String) async throws {
        let _: PhoneOK = try await post("term/write", ["term": .string(term), "data": .string(data)])
    }

    func termResize(term: String, cols: Int, rows: Int) async throws {
        let _: PhoneOK = try await post("term/resize", ["term": .string(term), "cols": .int(cols), "rows": .int(rows)])
    }

    func termClose(term: String) async throws {
        let _: PhoneOK = try await post("term/close", ["term": .string(term)])
    }
}
