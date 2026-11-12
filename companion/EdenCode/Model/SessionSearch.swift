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
        /// Who wrote it, as the Mac's chat search says: "user", "assistant", "draft" or
        /// "goal" ("" from a Mac before 2026-11-11, which didn't say).
        var role: String
        /// Its place in the answer (a session can have several).
        var n = 0
        var id: String { "\(session)-\(n)" }

        init(session: Int, title: String, snippet: String, at: Date? = nil, role: String = "", n: Int = 0) {
            self.session = session
            self.title = title
            self.snippet = snippet
            self.at = at
            self.role = role
            self.n = n
        }

        /// ⌘K's prefix for it (the Mac's app.js): "You:", "Eden Code:", "Draft:"; none for a
        /// goal, or from a Mac that doesn't say who wrote it.
        var who: String {
            switch role {
            case "user": "You:"
            case "assistant": "Eden Code:"
            case "draft": "Draft:"
            default: ""
            }
        }

        private enum Key: String, CodingKey { case id, title, snippet, at, role }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.integer(.id) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "chat without a session"))
            }
            session = id
            title = c.text(.title).flatMap { $0.trimmed.isEmpty ? nil : $0 } ?? "Session \(id)"
            snippet = c.text(.snippet) ?? ""
            at = c.date(.at)
            role = c.text(.role) ?? ""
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
    /// The parts the Mac stopped at its time limit ("chats", "files", "code", "symbols"; a Mac
    /// before 2026-11-11 says only that the answer isn't complete).
    var cut: [String] = []

    init(q: String = "", sessions: [Session] = [], chats: [Chat] = [], files: [File] = [], code: [Code] = [],
         symbols: [Symbol] = [], complete: Bool = true, cut: [String] = []) {
        self.q = q
        self.sessions = sessions
        self.chats = chats
        self.files = files
        self.code = code
        self.symbols = symbols
        self.complete = complete
        self.cut = cut
        number()
    }

    private enum Key: String, CodingKey { case q, sessions, chats, files, code, symbols, complete, cut }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        q = c.text(.q) ?? ""
        sessions = c.list(Session.self, .sessions)
        chats = c.list(Chat.self, .chats)
        files = c.list(File.self, .files)
        code = c.list(Code.self, .code)
        symbols = c.list(Symbol.self, .symbols)
        complete = c.flag(.complete) ?? true
        cut = c.list(String.self, .cut)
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

/// The search (2026-11-11, the owner: "the search is garbage, it should be the same backend as
/// Eden Code desktop"): the Mac's ⌘K search, asked once the typing pauses (250 ms), each new
/// ask stopping the one before (its request is cancelled). One letter, or a Mac that can't be
/// reached or can't search, matches the session titles on this iPhone instead.
///
/// What's typed (`text`) is read by the field alone. The results read `words`, which follow
/// what's typed once the typing pauses (the first letter, the last one going and the Search
/// key at once), and the Mac's answer: a key draws the field, never the list under it (the
/// iPhone's full-screen search, 2 A). The screen reads `active`, which changes when the first
/// letter comes and the last one goes.
@MainActor
@Observable
final class SessionSearch {
    /// Why the Mac's search isn't what shows.
    enum Fallback: Equatable {
        /// The Mac couldn't be reached (or the iPhone is offline).
        case offline
        /// The Mac's Eden Code has no search yet (an older version).
        case olderMac
        /// The Mac doesn't know this iPhone anymore (401): it has to be paired again.
        case unpaired
    }

    /// What's typed in the search field.
    var text = "" {
        didSet { if text != oldValue { typed() } }
    }
    /// What's typed, trimmed.
    private(set) var query = ""
    /// The words the results are for: `query` once the typing pauses.
    private(set) var words = ""
    /// Something is typed, or a project chosen: results show, not the list (or recent sessions).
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
    /// The typing pause (the speed tests lengthen it: on a loaded Mac a key can take longer).
    @ObservationIgnored var pause: Duration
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
        refresh(now: true)
    }

    /// Search: on the Mac when there's enough to look for, now (the keyboard's Search key).
    /// The same words already answered in full, or on their way: nothing new to ask.
    func submit() {
        if words == query, searching || answer.map({ $0.complete && $0.q.trimmed.lowercased() == query.lowercased() }) == true {
            return
        }
        schedule(now: true)
    }

    /// Only one project's (a file, code or symbol result), or every project again (nil). The
    /// words typed go: the project's sessions show, and what's typed next searches it.
    func choose(project: String?) {
        guard project != self.project || !text.isEmpty else { return }
        self.project = project
        if answer != nil { answer = nil }
        text = ""
        // Always: when only spaces were typed, the words searched for didn't change, so `text`
        // going said nothing, and the drawer stayed on results with no project (2026-11-11).
        refresh(now: true)
    }

    /// The search went off screen (a result opened, a card, a panel or the list over it): what
    /// was on its way to the Mac stops, and nothing more is asked. The words stay for the next
    /// time it opens (Close is what clears them), when they're asked again (resume).
    func leave() {
        pending?.cancel()
        pending = nil
        if searching { searching = false }
    }

    /// The search is on screen again: its words are asked again (what came before may be old,
    /// or cut short when it left).
    func resume() {
        guard !query.isEmpty || project != nil else { return }
        refresh(now: true)
    }

    /// Back to the list: nothing typed, no project.
    func reset() {
        if project != nil { project = nil }
        if answer != nil { answer = nil }
        text = ""
        refresh(now: true)
    }

    private func clear() {
        pending?.cancel()
        pending = nil
        if answer != nil { answer = nil }
        if fallback != nil { fallback = nil }
        if searching { searching = false }
    }

    private func typed() {
        let typed = text.trimmed
        guard typed != query else { return }  // (a space after a word searches nothing new)
        query = typed
        refresh(now: false)
    }

    private func refresh(now: Bool) {
        let isActive = !query.isEmpty || project != nil
        if isActive != active { active = isActive }
        schedule(now: now)
    }

    /// The results' words become what's typed, and the Mac is asked for them: at once for the
    /// first letter, the last one going and the Search key, else once the typing pauses.
    /// (Every property is only set when it changes: a set alone redraws what reads it.)
    private func schedule(now: Bool) {
        pending?.cancel()
        pending = nil
        let typed = query
        if now || typed.isEmpty || words.isEmpty {
            if let mac = settle(typed) {
                pending = Task { [weak self] in await self?.ask(mac, typed) }
            }
            return
        }
        // "Searching…" from the second letter on, as before; the results stay as they are.
        if typed.count >= Self.fromLetters, paired, mac != nil, online(), !searching { searching = true }
        let pause = pause
        pending = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled, let self, let mac = self.settle(typed) else { return }
            await self.ask(mac, typed)
        }
    }

    /// The results are for these words from now on. The Mac to ask for them, or nil: one
    /// letter (the titles here), no Mac, a Mac that can't search, no network (and why).
    private func settle(_ typed: String) -> (any CodeSearching)? {
        if words != typed { words = typed }
        guard typed.count >= Self.fromLetters else {
            if answer != nil { answer = nil }
            return quiet(nil)
        }
        guard paired else { return quiet(nil) }
        guard let mac else { return quiet(.olderMac) }
        guard online() else { return quiet(.offline) }
        if !searching { searching = true }
        return mac
    }

    private func quiet(_ why: Fallback?) -> (any CodeSearching)? {
        if fallback != why { fallback = why }
        if searching { searching = false }
        return nil
    }

    /// Asks the Mac; an answer cut short at its time limit is asked for once more (its files
    /// are warm then), and what came meanwhile shows.
    private func ask(_ mac: any CodeSearching, _ typed: String) async {
        let project = project, again = again
        var asked = 0
        while !Task.isCancelled {
            do {
                let found = try await mac.search(q: typed, project: project, limit: Self.limit)
                guard !Task.isCancelled else { return }
                answer = found
                if fallback != nil { fallback = nil }
                if !found.complete && asked == 0 {
                    asked += 1
                    try await Task.sleep(for: again)
                    continue
                }
                if searching { searching = false }
                return
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                let why: Fallback = switch error as? JarvisError {
                case .unsupported?: .olderMac
                case .unpaired?, .notPinned?: .unpaired
                default: .offline
                }
                if fallback != why { fallback = why }
                if searching { searching = false }
                return
            }
        }
    }

    /// The Mac's answer to show for the words: the one for these words, or the one for the
    /// words they grew from (or were cut back to) while the new one comes; never another
    /// search's.
    var shownAnswer: PhoneSearch? {
        guard fallback == nil, words.count >= Self.fromLetters, let answer else { return nil }
        let asked = answer.q.trimmed.lowercased(), now = words.lowercased()
        return now.hasPrefix(asked) || asked.hasPrefix(now) ? answer : nil
    }
}

/// The Mac's ⌘K groups, in its order.
enum SearchGroup: String, CaseIterable, Hashable, Sendable {
    case sessions, chats, files, code, symbols

    var title: String {
        switch self {
        case .sessions: "Sessions"
        case .chats: "Chats"
        case .files: "Files"
        case .code: "Code"
        case .symbols: "Symbols"
        }
    }

    /// Its rows, counted ("Show all 6 lines of code").
    var noun: String {
        switch self {
        case .code: "lines of code"
        default: title.lowercased()
        }
    }

    /// What's searched for it ("Still searching the code").
    var what: String {
        switch self {
        case .code: "the code"
        default: "the " + title.lowercased()
        }
    }

    /// The groups an answer that isn't complete left short: the ones the Mac names, or (a Mac
    /// before 2026-11-11, which doesn't) the code, its slow part.
    static func cut(_ answer: PhoneSearch) -> Set<SearchGroup> {
        guard !answer.complete else { return [] }
        let named = Set(answer.cut.compactMap(SearchGroup.init(rawValue:)))
        return named.isEmpty ? [.code] : named
    }
}

/// What a search shows: the Mac's answer grouped as ⌘K groups it, or (one letter, no answer
/// yet, the Mac not answering) the sessions on this iPhone whose title or project matches.
struct SearchResults: Equatable {
    enum Note: Equatable {
        case searching
        case offline
        case olderMac
        case unpaired
        case cutShort

        /// Why the titles on this iPhone show instead of the Mac's answer (nil: they don't).
        var why: Note? { self == .offline || self == .olderMac || self == .unpaired ? self : nil }
    }

    var sessions: [PhoneSearch.Session] = []
    var chats: [PhoneSearch.Chat] = []
    var files: [PhoneSearch.File] = []
    var code: [PhoneSearch.Code] = []
    var symbols: [PhoneSearch.Symbol] = []
    /// The sessions are this iPhone's own list (matched by title), not the Mac's answer.
    var local = false
    var note: Note?
    /// The words marked in the rows: the ones the answer is for (or the ones typed, for the
    /// titles here).
    var words = ""
    /// Groups still being searched: "Searching…" on their title lines (the iPhone's screen).
    var pending: Set<SearchGroup> = []
    /// Groups the Mac stopped at its time limit, even when asked again.
    var cut: Set<SearchGroup> = []
    /// The Mac is asked and hasn't answered these words (nor ones they grew from) yet.
    var waiting = false

    var isEmpty: Bool { sessions.isEmpty && chats.isEmpty && files.isEmpty && code.isEmpty && symbols.isEmpty }

    /// The groups in order (⌘K's: sessions first), each with its title; empty ones left out.
    var groups: [String] { found.map(\.title) }

    /// The groups with something in them, in order.
    var found: [SearchGroup] { SearchGroup.allCases.filter { count($0) > 0 } }

    /// The groups the iPhone's screen shows: the ones with something in them, and the ones
    /// still being searched or cut short (their title says so, with or without rows).
    var shown: [SearchGroup] { SearchGroup.allCases.filter { count($0) > 0 || pending.contains($0) || cut.contains($0) } }

    func count(_ group: SearchGroup) -> Int {
        switch group {
        case .sessions: sessions.count
        case .chats: chats.count
        case .files: files.count
        case .code: code.count
        case .symbols: symbols.count
        }
    }

    @MainActor
    static func of(_ search: SessionSearch, home: PhoneHome) -> SearchResults {
        if let answer = search.shownAnswer {
            var out = SearchResults(sessions: answer.sessions, chats: answer.chats, files: answer.files, code: answer.code,
                                    symbols: answer.symbols,
                                    note: search.searching ? .searching : answer.complete ? nil : .cutShort)
            out.words = answer.q.trimmed
            let cut = SearchGroup.cut(answer)
            if search.searching {
                // Asked again for its parts cut short; or these are the answer to the words
                // the typed ones grew from, and every group is being searched again.
                let same = answer.q.trimmed.lowercased() == search.words.lowercased()
                out.pending = same ? cut : Set(out.found)
            } else {
                out.cut = cut
            }
            return out
        }
        var out = SearchResults(sessions: local(home, query: search.words, project: search.project), local: true)
        out.words = search.words
        if search.searching {
            out.note = .searching
            out.waiting = true
        } else {
            switch search.fallback {
            case .offline?: out.note = .offline
            case .olderMac?: out.note = .olderMac
            case .unpaired?: out.note = .unpaired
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

    /// The search's recent sessions, before anything is typed (02-search-a-2): the ones at
    /// work first, as ⌘K's Recent sessions (one at work is now), then the newest first. An
    /// archived one is left out, unless it waits on the owner.
    static func recent(_ home: PhoneHome) -> [PhoneSummary] {
        let kept = home.sessions.filter { !$0.archived || home.needsYou($0) }
        let working = kept.filter { $0.status == .working && !home.needsYou($0) }
        let rest = kept.filter { !($0.status == .working && !home.needsYou($0)) }
        return PhoneHome.newestFirst(working) + PhoneHome.newestFirst(rest)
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
