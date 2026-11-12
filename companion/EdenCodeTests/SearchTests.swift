import XCTest
@testable import EdenCode

/// The drawer's search (2026-11-11): the Mac's ⌘K search through GET /search, asked once the
/// typing pauses, each new ask cancelling the one on its way; the titles on this iPhone when
/// the Mac can't answer; grouped as the desktop palette groups it.
@MainActor
final class SearchTests: XCTestCase {
    /// A Mac's search that answers as it's told, after a while, and remembers what it was asked
    /// and which asks were let go of.
    final class FakeMac: CodeSearching, @unchecked Sendable {
        private let lock = NSLock()
        private var _asked: [String] = []
        private var _cancelled: [String] = []
        private var _incomplete: Set<String> = []
        var delay: Duration = .zero
        var error: Error?
        /// Words whose first answer comes cut short (complete false).
        var cutShort: Set<String> = []
        /// Every answer cut short.
        var alwaysCutShort = false

        var asked: [String] { lock.withLock { _asked } }
        var cancelled: [String] { lock.withLock { _cancelled } }

        func search(q: String, project: String?, limit: Int) async throws -> PhoneSearch {
            let key = project.map { "\(q)|\($0)" } ?? q
            let first = lock.withLock {
                _asked.append(key)
                return _incomplete.insert(q).inserted
            }
            do {
                try await Task.sleep(for: delay)
            } catch {
                lock.withLock { _cancelled.append(key) }
                throw error
            }
            if let error { throw error }
            let complete = !(alwaysCutShort || (first && cutShort.contains(q)))
            return PhoneSearch(q: q, sessions: [.init(id: 5, title: "Fix share-sheet crash", project: project ?? "askeden", status: .working)],
                               chats: [.init(session: 5, title: "Fix share-sheet crash", snippet: "the \(q) crashes")],
                               complete: complete)
        }
    }

    private let home = PhoneHome(sessions: [
        PhoneSummary(id: 5, title: "Fix share-sheet crash", project: "askeden", status: .working, updatedAt: Date()),
        PhoneSummary(id: 4, title: "Chat list redesign", project: "eden messenger", status: .done, updatedAt: Date().addingTimeInterval(-600)),
        PhoneSummary(id: 9, title: "README refresh", project: "model router", status: .done, updatedAt: Date().addingTimeInterval(-6000)),
    ])

    private func make(_ mac: FakeMac?, pause: Duration = .milliseconds(60)) -> SessionSearch {
        let search = SessionSearch(pause: pause, again: .milliseconds(30))
        search.online = { true }
        search.use(searching: mac)
        return search
    }

    private func until(_ done: () -> Bool, _ what: String = "") async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(done(), what)
    }

    private func type(_ words: String, into search: SessionSearch, gap: Duration = .milliseconds(15)) async throws {
        for end in words.indices {
            search.text = String(words[...end])
            try await Task.sleep(for: gap)
        }
    }

    // MARK: - The answer

    func testTheAnswerReadsAsTheMacSendsIt() throws {
        let json = """
        {"q": "share", "complete": false,
         "sessions": [{"id": 5, "title": "Fix share-sheet crash", "project": "askeden", "status": "working", "snippet": "The share sheet crashes"},
                      {"id": "6", "title": "", "project": "askeden", "status": "needs_you"}, {"title": "no id"}],
         "chats": [{"id": 5, "title": "Fix share-sheet crash", "snippet": "…the share sheet…", "at": "2026-11-11T00:53:34-08:00"},
                   {"id": 5, "title": "Fix share-sheet crash", "snippet": "again", "at": ""}],
         "files": [{"project": "askeden", "path": "web/chat/share.js"}, {"project": "askeden"}],
         "code": [{"project": "askeden", "path": "web/chat/share.js", "line": 41, "text": "async function share() {"},
                  {"project": "askeden", "path": "web/chat/share.js", "line": "42", "text": "const url"}],
         "symbols": [{"project": "askeden", "name": "share", "kind": "function", "path": "web/chat/share.js", "line": 40},
                     {"project": "askeden", "name": "", "kind": "class", "path": "ios/ShareSheet.swift"}]}
        """
        let found = try LiveBackend.decode(PhoneSearch.self, Data(json.utf8))
        XCTAssertEqual(found.q, "share")
        XCTAssertFalse(found.complete)
        XCTAssertEqual(found.sessions.map(\.id), [5, 6])  // the one without an id is skipped
        XCTAssertEqual(found.sessions[1].title, "askeden")  // no title: its project
        XCTAssertEqual(found.sessions[1].status, .needsYou)
        XCTAssertEqual(found.chats.map(\.session), [5, 5])
        XCTAssertNotEqual(found.chats[0].id, found.chats[1].id)  // a session's two messages stay apart
        XCTAssertNotNil(found.chats[0].at)
        XCTAssertNil(found.chats[1].at)
        XCTAssertEqual(found.files.map(\.path), ["web/chat/share.js"])  // the one without a path is skipped
        XCTAssertEqual(found.code.map(\.line), [41, 42])
        XCTAssertEqual(found.symbols.map(\.name), ["share", "ShareSheet.swift"])  // no name: its file's
        XCTAssertEqual(found.symbols.map(\.mark), ["ƒ", "◈"])  // ⌘K's marks
        // An answer with nothing in it, as an empty Mac sends it, is complete.
        let empty = try LiveBackend.decode(PhoneSearch.self, Data(#"{"q": "x"}"#.utf8))
        XCTAssertTrue(empty.complete)
        XCTAssertTrue(empty.isEmpty)
    }

    // MARK: - Asking the Mac

    func testTheMacIsAskedOnceTheTypingPauses() async throws {
        let mac = FakeMac()
        let search = make(mac)
        try await type("share", into: search)
        XCTAssertTrue(search.searching)  // "Searching…" from the second letter
        try await until({ !search.searching }, "the answer came")
        XCTAssertEqual(mac.asked, ["share"])  // one ask for five keys
        XCTAssertEqual(search.answer?.q, "share")
        let results = SearchResults.of(search, home: home)
        XCTAssertFalse(results.local)
        XCTAssertNil(results.note)
        XCTAssertEqual(results.groups, ["Sessions", "Chats"])
    }

    func testANewSearchCancelsTheOneOnItsWay() async throws {
        let mac = FakeMac()
        mac.delay = .milliseconds(500)
        let search = make(mac)
        search.text = "share"
        try await until({ mac.asked == ["share"] }, "the first ask went")
        search.text = "share sheet"
        try await until({ !search.searching }, "the second answer came")
        XCTAssertEqual(mac.asked, ["share", "share sheet"])
        XCTAssertEqual(mac.cancelled, ["share"])  // the first request was let go of
        XCTAssertEqual(search.answer?.q, "share sheet")  // and never shown
    }

    func testTheKeyboardsSearchKeyAsksAtOnce() async throws {
        let mac = FakeMac()
        let search = make(mac, pause: .seconds(30))
        search.text = "share"
        search.submit()
        try await until({ search.answer != nil }, "answered without the pause")
        XCTAssertEqual(mac.asked, ["share"])
    }

    func testOneLetterMatchesTheTitlesHereWithoutAskingTheMac() async throws {
        let mac = FakeMac()
        let search = make(mac)
        search.text = "r"
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(mac.asked, [])
        XCTAssertTrue(search.active)
        XCTAssertFalse(search.searching)
        let results = SearchResults.of(search, home: home)
        XCTAssertTrue(results.local)
        XCTAssertEqual(results.sessions.map(\.id), [5, 4, 9])  // "r" in each title, newest first
        search.text = ""
        XCTAssertFalse(search.active)  // the drawer's own list again
    }

    func testAMacThatCantBeReachedLeavesTheTitlesHere() async throws {
        let mac = FakeMac()
        mac.error = JarvisError.unreachable("no route")
        let search = make(mac)
        try await type("chat", into: search)
        try await until({ !search.searching })
        XCTAssertEqual(search.fallback, .offline)
        var results = SearchResults.of(search, home: home)
        XCTAssertTrue(results.local)
        XCTAssertEqual(results.note, .offline)
        XCTAssertEqual(results.sessions.map(\.title), ["Chat list redesign"])
        // The Mac answers again: its search is back ("Searching…" while it's asked).
        mac.error = nil
        search.text = "chat l"
        XCTAssertEqual(SearchResults.of(search, home: home).note, .searching)
        try await until({ search.answer?.q == "chat l" && !search.searching })
        XCTAssertNil(search.fallback)
        results = SearchResults.of(search, home: home)
        XCTAssertFalse(results.local)
    }

    func testAnOlderMacOrNoNetworkSearchesTheTitlesHere() async throws {
        let older = FakeMac()
        older.error = JarvisError.unsupported  // 404: no /search on that Mac yet
        var search = make(older)
        search.text = "readme"
        try await until({ search.fallback != nil })
        XCTAssertEqual(search.fallback, .olderMac)
        XCTAssertEqual(SearchResults.of(search, home: home).sessions.map(\.id), [9])

        search = make(nil)  // a backend without search at all
        search.text = "readme"
        XCTAssertEqual(search.fallback, .olderMac)

        let mac = FakeMac()
        search = make(mac)
        search.online = { false }
        search.text = "readme"
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(mac.asked, [])  // nothing sent while the iPhone is offline
        XCTAssertEqual(search.fallback, .offline)
        XCTAssertEqual(SearchResults.of(search, home: home).note, .offline)
    }

    func testAnAnswerCutShortIsAskedForOnceMore() async throws {
        let mac = FakeMac()
        mac.cutShort = ["share"]
        mac.delay = .milliseconds(200)
        let search = make(mac)
        search.text = "share"
        try await until({ search.answer != nil })
        XCTAssertFalse(search.answer?.complete ?? true)
        XCTAssertTrue(search.searching)  // still "Searching…": it asks again
        XCTAssertEqual(SearchResults.of(search, home: home).note, .searching)
        try await until({ !search.searching })
        XCTAssertEqual(mac.asked, ["share", "share"])
        XCTAssertNil(SearchResults.of(search, home: home).note)
        // Cut short twice: what came shows, and says so.
        mac.alwaysCutShort = true
        search.text = "sheet"
        try await until({ search.answer?.q == "sheet" && !search.searching })
        XCTAssertEqual(mac.asked.suffix(2), ["sheet", "sheet"])
        XCTAssertEqual(SearchResults.of(search, home: home).note, .cutShort)
    }

    func testWhileTheNextAnswerComesOnlyARelatedOneShows() async throws {
        let mac = FakeMac()
        let search = make(mac)
        search.text = "share"
        try await until({ search.answer?.q == "share" && !search.searching })
        mac.delay = .seconds(5)
        search.text = "share sh"  // more letters: the answer for "share" stays while it comes
        XCTAssertEqual(search.shownAnswer?.q, "share")
        XCTAssertEqual(SearchResults.of(search, home: home).note, .searching)
        search.text = "readme"  // other words: not "share"'s answer, the titles here meanwhile
        XCTAssertNil(search.shownAnswer)
        XCTAssertTrue(SearchResults.of(search, home: home).local)
        XCTAssertEqual(SearchResults.of(search, home: home).sessions.map(\.id), [9])
    }

    // MARK: - A project

    func testAFileCodeOrSymbolKeepsTheSearchToItsProject() async throws {
        let mac = FakeMac()
        let search = make(mac)
        search.text = "share"
        try await until({ search.answer != nil && !search.searching })
        search.choose(project: "askeden")  // a file of askeden's tapped
        XCTAssertEqual(search.text, "")
        XCTAssertTrue(search.active)  // the project's sessions show, not the drawer's list
        XCTAssertEqual(SearchResults.of(search, home: home).sessions.map(\.id), [5])
        search.text = "sheet"
        try await until({ search.answer?.q == "sheet" && !search.searching })
        XCTAssertEqual(mac.asked.last, "sheet|askeden")  // asked within the project
        search.choose(project: nil)  // ✕
        XCTAssertNil(search.project)
        XCTAssertFalse(search.active)
    }

    /// ✕ on the project after only spaces were typed: the drawer's own list again. (The words
    /// searched for were empty before and after, so the search stayed "active": the drawer kept
    /// showing every session as results, without its Inbox, Queue, Mac and Settings.)
    func testLettingTheProjectGoAfterOnlySpacesEndsTheSearch() {
        let search = make(FakeMac())
        search.choose(project: "askeden")
        search.text = "  "
        XCTAssertTrue(search.active)
        search.choose(project: nil)  // ✕
        XCTAssertNil(search.project)
        XCTAssertEqual(search.text, "")
        XCTAssertFalse(search.active)
        search.choose(project: "askeden")
        search.text = " "
        search.reset()
        XCTAssertNil(search.project)
        XCTAssertFalse(search.active)
    }

    func testResultsGroupAsTheDesktopPaletteDoes() {
        var results = SearchResults(sessions: [.init(id: 1, title: "a", project: "p")],
                                    files: [.init(project: "p", path: "a.swift")],
                                    symbols: [.init(project: "p", name: "a", kind: "function", path: "a.swift", line: 1)])
        XCTAssertEqual(results.groups, ["Sessions", "Files", "Symbols"])  // empty groups left out
        results.chats = [.init(session: 1, title: "a", snippet: "b")]
        results.code = [.init(project: "p", path: "a.swift", line: 2, text: "let a")]
        XCTAssertEqual(results.groups, ["Sessions", "Chats", "Files", "Code", "Symbols"])
    }

    /// The store gives the search its Mac, and a new Mac (or the demo) starts it afresh.
    func testTheStoreSearchesTheDemoAndForgetsWithANewMac() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.search.online = { true }
        store.search.text = "session"
        try await until({ store.search.answer != nil && !store.search.searching }, "the demo answered")
        let results = SearchResults.of(store.search, home: store.home)
        XCTAssertEqual(results.groups, ["Sessions", "Chats", "Files", "Code", "Symbols"])
        XCTAssertTrue(results.files.contains { $0.path == "src/checkout/session.ts" })
        store.startDemo()  // the Mac in use changes: what was found goes
        XCTAssertNil(store.search.answer)
    }

    /// Another Mac in use while words are typed (its menu sits under the results once the
    /// keyboard goes): the words are asked of the new Mac, and a project, the last Mac's, goes.
    /// (Before, the search stopped there: the new Mac's titles showed, with nothing saying so.)
    func testWordsTypedAreAskedOfTheNextMac() async throws {
        let first = FakeMac(), next = FakeMac()
        let search = make(first)
        search.choose(project: "askeden")
        search.text = "share"
        try await until({ search.answer != nil && !search.searching }, "the first Mac answered")
        search.use(searching: next)
        XCTAssertNil(search.answer)  // the last Mac's answer goes
        XCTAssertNil(search.project)
        XCTAssertTrue(search.active)  // the words are still there
        XCTAssertTrue(search.searching)
        try await until({ search.answer != nil && !search.searching }, "the next Mac answered")
        XCTAssertEqual(next.asked, ["share"])
        XCTAssertEqual(first.asked, ["share|askeden"])
        search.text = ""
        search.use(searching: first)  // nothing typed: nothing asked
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(first.asked, ["share|askeden"])
        XCTAssertFalse(search.active)
    }
}
