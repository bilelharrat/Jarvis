import Foundation
import Observation

/// GET /api/code/phone/search?q=&project=&limit= (2026-11-11): what the Mac's ⌘K palette finds
/// for the same words, from the same functions (features/_code_phone_search.py). Sessions and
/// chats open a session; files, code and symbols belong to a project. `complete` is false when
/// a slow part (the code's grep, the chat records, the index) was cut short by its time limit.
struct PhoneSearch: Equatable, Sendable, Decodable {
    struct Session: Identifiable, Equatable, Sendable, Decodable {
        var id: Int
        var title: String
        var project: String
        var status: CodeStatus
        var snippet: String

        /// Its row's identity in the drawer, apart from the same session's row in the list.
        var rowID: String { "found-\(id)" }

        init(id: Int, title: String, project: String, status: CodeStatus = .unknown, snippet: String = "") {
            self.id = id
            self.title = title
            self.project = project
            self.status = status
            self.snippet = snippet
        }

        private enum Key: String, CodingKey { case id, title, project, status, snippet }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.integer(.id) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "session without an id"))
            }
            self.id = id
            project = c.text(.project) ?? ""
            title = c.text(.title).flatMap { $0.trimmed.isEmpty ? nil : $0 } ?? (project.isEmpty ? "Eden Code" : project)
            status = c.object(CodeStatus.self, .status) ?? .unknown
            snippet = c.text(.snippet) ?? ""
        }
    }

    /// A message that matches, in its session (`session` is the session's id).
    struct Chat: Identifiable, Equatable, Sendable, Decodable {
        var session: Int
        var title: String
        var snippet: String
        var at: Date?
        /// Its place in the answer (a session can have several).
        var n = 0
        var id: String { "\(session)-\(n)" }

        init(session: Int, title: String, snippet: String, at: Date? = nil, n: Int = 0) {
            self.session = session
            self.title = title
            self.snippet = snippet
            self.at = at
            self.n = n
        }

        private enum Key: String, CodingKey { case id, title, snippet, at }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.integer(.id) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "chat without a session"))
            }
            session = id
            title = c.text(.title).flatMap { $0.trimmed.isEmpty ? nil : $0 } ?? "Session \(id)"
            snippet = c.text(.snippet) ?? ""
            at = c.date(.at)
        }
    }

    struct File: Identifiable, Equatable, Sendable, Decodable {
        var project: String
        var path: String
        var id: String { "\(project)/\(path)" }

        init(project: String, path: String) {
            self.project = project
            self.path = path
        }

        private enum Key: String, CodingKey { case project, path }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let path = c.text(.path), !path.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "file without a path"))
            }
            self.path = path
            project = c.text(.project) ?? ""
        }
    }

    /// A line of code that matches.
    struct Code: Identifiable, Equatable, Sendable, Decodable {
        var project: String
        var path: String
        var line: Int
        var text: String
        var n = 0
        var id: String { "\(project)/\(path):\(line)#\(n)" }

        init(project: String, path: String, line: Int, text: String, n: Int = 0) {
            self.project = project
            self.path = path
            self.line = line
            self.text = text
            self.n = n
        }

        private enum Key: String, CodingKey { case project, path, line, text }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let path = c.text(.path), !path.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "code without a path"))
            }
            self.path = path
            project = c.text(.project) ?? ""
            line = c.integer(.line) ?? 1
            text = c.text(.text) ?? ""
        }
    }

    /// A function, class… the project's code index knows.
    struct Symbol: Identifiable, Equatable, Sendable, Decodable {
        var project: String
        var name: String
        var kind: String
        var path: String
        var line: Int
        var n = 0
        var id: String { "\(project)/\(path):\(line):\(name)#\(n)" }

        init(project: String, name: String, kind: String, path: String, line: Int, n: Int = 0) {
            self.project = project
            self.name = name
            self.kind = kind
            self.path = path
            self.line = line
            self.n = n
        }

        private enum Key: String, CodingKey { case project, name, kind, path, line }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            let path = c.text(.path) ?? ""
            guard let name = c.text(.name).flatMap({ $0.isEmpty ? nil : $0 }) ?? path.split(separator: "/").last.map(String.init) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "symbol without a name"))
            }
            self.name = name
            self.path = path
            project = c.text(.project) ?? ""
            kind = c.text(.kind) ?? ""
            line = c.integer(.line) ?? 1
        }

        /// ⌘K's mark for it: ◈ a class (or type), ƒ the rest.
        var mark: String { ["class", "struct", "type", "interface", "enum", "protocol"].contains(kind.lowercased()) ? "◈" : "ƒ" }
    }

    var q: String = ""
    var sessions: [Session] = []
    var chats: [Chat] = []
    var files: [File] = []
    var code: [Code] = []
    var symbols: [Symbol] = []
    var complete = true

    init(q: String = "", sessions: [Session] = [], chats: [Chat] = [], files: [File] = [], code: [Code] = [],
         symbols: [Symbol] = [], complete: Bool = true) {
        self.q = q
        self.sessions = sessions
        self.chats = chats
        self.files = files
        self.code = code
        self.symbols = symbols
        self.complete = complete
        number()
    }

    private enum Key: String, CodingKey { case q, sessions, chats, files, code, symbols, complete }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        q = c.text(.q) ?? ""
        sessions = c.list(Session.self, .sessions)
        chats = c.list(Chat.self, .chats)
        files = c.list(File.self, .files)
        code = c.list(Code.self, .code)
        symbols = c.list(Symbol.self, .symbols)
        complete = c.flag(.complete) ?? true
        number()
    }

    /// Each result's place, so two alike (a session's two messages, a line found twice) stay apart.
    private mutating func number() {
        for i in chats.indices { chats[i].n = i }
        for i in code.indices { code[i].n = i }
        for i in symbols.indices { symbols[i].n = i }
    }

    var isEmpty: Bool { sessions.isEmpty && chats.isEmpty && files.isEmpty && code.isEmpty && symbols.isEmpty }
}

/// A backend with the Mac's search (the live Mac, the demo). One without it (an older Mac's
/// answers 404) is searched on the iPhone: the session titles it has.
protocol CodeSearching: Sendable {
    func search(q: String, project: String?, limit: Int) async throws -> PhoneSearch
}

/// The drawer's search (2026-11-11, the owner: "the search is garbage, it should be the same
/// backend as Eden Code desktop"): the Mac's ⌘K search, asked once the typing pauses (250 ms),
/// each new ask stopping the one before (its request is cancelled). One letter, or a Mac that
/// can't be reached or can't search, matches the session titles on this iPhone instead.
///
/// What's typed (`text`) is read by the field alone; the drawer reads `active`, which changes
/// when the first letter comes and the last one goes, and the results read the rest.
@MainActor
@Observable
final class SessionSearch {
    /// Why the Mac's search isn't what shows.
    enum Fallback: Equatable {
        /// The Mac couldn't be reached (or the iPhone is offline).
        case offline
        /// The Mac's Eden Code has no search yet (an older version).
        case olderMac
    }

    /// What's typed in the drawer's search field.
    var text = "" {
        didSet { if text != oldValue { typed() } }
    }
    /// The words searched for: `text` trimmed.
    private(set) var query = ""
    /// Something is typed, or a project chosen: the drawer shows results, not its list.
    private(set) var active = false
    /// Only this project's (a file, a line of code or a symbol tapped; ✕ lets it go).
    private(set) var project: String?
    /// The Mac's last answer; it stays while the next is on its way.
    private(set) var answer: PhoneSearch?
    /// A search is waiting out the typing pause or on its way: "Searching…".
    private(set) var searching = false
    /// Why the titles on this iPhone show instead of the Mac's answer; nil while it answers.
    private(set) var fallback: Fallback?

    /// The Mac's search (or the demo's); nil when it has none (an older Mac).
    @ObservationIgnored private var mac: (any CodeSearching)?
    /// A Mac (or the demo) is in use at all.
    @ObservationIgnored private var paired = false
    /// The iPhone's network is up (the store's NetworkWatch; the tests set their own).
    @ObservationIgnored var online: () -> Bool = { NetworkWatch.shared.online }
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private let again: Duration
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// From how many letters the Mac is asked (⌘K's: one letter matches titles only).
    static let fromLetters = 2
    static let limit = 40

    /// `pause`: the typing pause before asking; `again`: before asking once more for an answer
    /// that was cut short.
    init(pause: Duration = .milliseconds(250), again: Duration = .milliseconds(400)) {
        self.pause = pause
        self.again = again
    }

    /// The Mac in use (or the demo), from the store when it changes: what was found goes, and
    /// the words typed are asked of the new one.
    func use(_ backend: (any CodeBackend)?) {
        use(searching: backend as? any CodeSearching, paired: backend != nil)
    }

    /// A search alone (a backend without it: `searching` nil, `paired` true).
    func use(searching mac: (any CodeSearching)?, paired: Bool = true) {
        self.mac = mac
        self.paired = paired
        clear()
        // A project is the last Mac's. The words stay and are asked of this one (2026-11-11:
        // the search stopped at a Mac switch, showing the new Mac's titles as if they were it).
        if project != nil { project = nil }
        refresh()
    }

    /// Search: on the Mac when there's enough to look for, now (the keyboard's Search key).
    func submit() {
        schedule(now: true)
    }

    /// Only one project's (a file, code or symbol result), or every project again (nil). The
    /// words typed go: the project's sessions show, and what's typed next searches it.
    func choose(project: String?) {
        guard project != self.project || !text.isEmpty else { return }
        self.project = project
        answer = nil
        text = ""
        // Always: when only spaces were typed, the words searched for didn't change, so `text`
        // going said nothing, and the drawer stayed on results with no project (2026-11-11).
        refresh()
    }

    /// Back to the drawer's list: nothing typed, no project.
    func reset() {
        project = nil
        answer = nil
        text = ""
        refresh()
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        answer = nil
        fallback = nil
        if searching { searching = false }
    }

    private func typed() {
        let words = text.trimmed
        guard words != query else { return }  // (a space after a word searches nothing new)
        query = words
        refresh()
    }

    private func refresh() {
        let isActive = !query.isEmpty || project != nil
        if isActive != active { active = isActive }
        schedule(now: false)
    }

    private func schedule(now: Bool) {
        pending?.cancel()
        pending = nil
        guard query.count >= Self.fromLetters else {
            // Nothing typed, or one letter: the drawer's list, or the titles here.
            answer = nil
            fallback = nil
            if searching { searching = false }
            return
        }
        guard paired else {
            if searching { searching = false }
            return
        }
        guard let mac else {
            fallback = .olderMac
            if searching { searching = false }
            return
        }
        guard online() else {
            fallback = .offline
            if searching { searching = false }
            return
        }
        if !searching { searching = true }
        let words = query, project = project, pause = now ? .zero : pause, again = again
        pending = Task { [weak self] in
            if pause > .zero {
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled else { return }
            }
            var asked = 0
            while true {
                do {
                    let found = try await mac.search(q: words, project: project, limit: Self.limit)
                    guard !Task.isCancelled, let self else { return }
                    self.answer = found
                    self.fallback = nil
                    // Cut short (its slow part stopped at its time limit): once more, as the
                    // Mac's files are warm now; then what came is what shows.
                    if !found.complete && asked == 0 {
                        asked += 1
                        try await Task.sleep(for: again)
                        continue
                    }
                    self.searching = false
                    return
                } catch {
                    guard !Task.isCancelled, !(error is CancellationError), let self else { return }
                    self.fallback = (error as? JarvisError) == .unsupported ? .olderMac : .offline
                    self.searching = false
                    return
                }
            }
        }
    }

    /// The Mac's answer to show for what's typed now: the one for these words, or the one for
    /// the words they grew from (or were cut back to) while the new one comes; never another
    /// search's.
    var shownAnswer: PhoneSearch? {
        guard fallback == nil, query.count >= Self.fromLetters, let answer else { return nil }
        let asked = answer.q.lowercased(), now = query.lowercased()
        return now.hasPrefix(asked) || asked.hasPrefix(now) ? answer : nil
    }
}

/// What the drawer shows for a search: the Mac's answer grouped as ⌘K groups it, or (one
/// letter, no answer yet, the Mac not answering) the sessions on this iPhone whose title or
/// project matches.
struct SearchResults: Equatable {
    enum Note: Equatable {
        case searching
        case offline
        case olderMac
        case cutShort
    }

    var sessions: [PhoneSearch.Session] = []
    var chats: [PhoneSearch.Chat] = []
    var files: [PhoneSearch.File] = []
    var code: [PhoneSearch.Code] = []
    var symbols: [PhoneSearch.Symbol] = []
    /// The sessions are this iPhone's own list (matched by title), not the Mac's answer.
    var local = false
    var note: Note?

    var isEmpty: Bool { sessions.isEmpty && chats.isEmpty && files.isEmpty && code.isEmpty && symbols.isEmpty }

    /// The groups in order (⌘K's: sessions first), each with its title; empty ones left out.
    var groups: [String] {
        var out: [String] = []
        if !sessions.isEmpty { out.append("Sessions") }
        if !chats.isEmpty { out.append("Chats") }
        if !files.isEmpty { out.append("Files") }
        if !code.isEmpty { out.append("Code") }
        if !symbols.isEmpty { out.append("Symbols") }
        return out
    }

    @MainActor
    static func of(_ search: SessionSearch, home: PhoneHome) -> SearchResults {
        if let answer = search.shownAnswer {
            return SearchResults(sessions: answer.sessions, chats: answer.chats, files: answer.files, code: answer.code,
                                 symbols: answer.symbols,
                                 note: search.searching ? .searching : answer.complete ? nil : .cutShort)
        }
        var out = SearchResults(sessions: local(home, query: search.query, project: search.project), local: true)
        if search.searching {
            out.note = .searching
        } else {
            switch search.fallback {
            case .offline?: out.note = .offline
            case .olderMac?: out.note = .olderMac
            case nil: out.note = nil
            }
        }
        return out
    }

    /// The iPhone's own sessions whose title or project has the words (any case), newest first;
    /// only the project's when one is chosen.
    static func local(_ home: PhoneHome, query: String, project: String?) -> [PhoneSearch.Session] {
        let words = query.lowercased()
        return PhoneHome.newestFirst(home.sessions)
            .filter { project == nil || $0.project == project }
            .filter { words.isEmpty || $0.title.lowercased().contains(words) || $0.project.lowercased().contains(words) }
            .map { PhoneSearch.Session(id: $0.id, title: $0.title, project: $0.project, status: home.needsYou($0) ? .needsYou : $0.status) }
    }
}

extension LiveBackend: CodeSearching {
    /// GET /search on the pinned connection (straight, or through the relay). The Mac stops its
    /// slow parts at about 1.2 s; the relay can add a little.
    func search(q: String, project: String?, limit: Int) async throws -> PhoneSearch {
        var items = [URLQueryItem(name: "limit", value: String(limit)), URLQueryItem(name: "q", value: q)]
        if let project, !project.isEmpty { items.append(URLQueryItem(name: "project", value: project)) }
        let data = try await api.request("api/code/phone/search", query: items, timeout: 10)
        return try Self.decode(PhoneSearch.self, data)
    }
}
