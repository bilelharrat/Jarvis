import Foundation

/// The demo's search: the Mac's answer, made from the demo's own sessions, messages and its
/// sample projects' files (nothing reaches a Mac). As the Mac: sessions whose title, project
/// or messages have the words, newest first; the messages, each with who wrote it; the files,
/// lines and symbols.
extension DemoBackend: CodeSearching {
    func search(q: String, project: String?, limit: Int) async throws -> PhoneSearch {
        try await Task.sleep(for: .milliseconds(150))  // (a Mac takes a moment: "Searching…" shows)
        let words = q.trimmed.lowercased()
        let sessions = PhoneHome.newestFirst(homeNow.sessions).filter { project == nil || $0.project == project }
        func summary(_ s: PhoneSummary, _ snippet: String = "") -> PhoneSearch.Session {
            PhoneSearch.Session(id: s.id, title: s.title, project: s.project, status: s.status, snippet: snippet)
        }
        guard !words.isEmpty else {
            return PhoneSearch(q: q, sessions: sessions.prefix(limit).map { summary($0) })
        }
        var found: [PhoneSearch.Session] = []
        var chats: [PhoneSearch.Chat] = []
        for session in sessions {
            // (Only the sessions with words of their own: the demo shows the same sample
            // conversation for the others.)
            let own = Self.ownWords.contains(session.id)
            let said = own ? view(session.id).entries.filter { ($0.role == .user || $0.role == .assistant) && $0.text.lowercased().contains(words) } : []
            for entry in said {
                // (The owner's message a few minutes before the reply, as in 02-search-a.)
                let at = entry.at ?? session.updatedAt.map { entry.role == .user ? $0.addingTimeInterval(-180) : $0 }
                chats.append(PhoneSearch.Chat(session: session.id, title: session.title, snippet: Self.snippet(entry.text, words), at: at,
                                              role: entry.role == .user ? "user" : "assistant"))
            }
            if session.title.lowercased().contains(words) || session.project.lowercased().contains(words) || !said.isEmpty {
                found.append(summary(session, said.first.map { Self.snippet($0.text, words) } ?? ""))
            }
        }
        chats = Self.bestFirst(chats, words)
        let place = project ?? "askeden"
        let paths = Self.askedenFiles + Self.demoFiles
        let files = paths.filter { $0.lowercased().contains(words) }.map { PhoneSearch.File(project: place, path: $0) }
        var code: [PhoneSearch.Code] = Self.askedenLines.filter { $0.text.lowercased().contains(words) }
            .map { PhoneSearch.Code(project: place, path: $0.path, line: $0.line, text: $0.text) }
        for path in Self.demoFiles {
            for (n, line) in Self.demoFile(path).split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where line.lowercased().contains(words) {
                code.append(PhoneSearch.Code(project: place, path: path, line: n + 1, text: String(line)))
            }
        }
        let symbols = Self.demoSymbols.filter { $0.name.lowercased().contains(words) }
            .map { PhoneSearch.Symbol(project: place, name: $0.name, kind: $0.kind, path: $0.path, line: $0.line) }
        var complete = true
        var cut: [String] = []
        #if DEBUG
        // A big project's code search: the first answer for these words stops at the Mac's
        // time limit with the lines found so far, and the next takes its time.
        if EdenDebug.searchSlowCode > 0 {
            let first = firstSearch(for: "\(project ?? "")|\(words)")
            if first {
                code = Array(code.prefix(2))
                complete = false
                cut = ["code"]
            } else {
                try await Task.sleep(for: .milliseconds(EdenDebug.searchSlowCode))
            }
        }
        #endif
        return PhoneSearch(q: q, sessions: Array(found.prefix(limit)), chats: Array(chats.prefix(limit)), files: Array(files.prefix(limit)),
                           code: Array(code.prefix(limit)), symbols: Array(symbols.prefix(limit)), complete: complete, cut: cut)
    }

    /// Best first, as the Mac's chat search ranks its matches: the typed words as a whole word
    /// before inside a longer one ("passkey" before "passkeys"), then the newest. (02-search-a's
    /// two rows: the owner's "Add passkey sign-in…", then "Done with the code…" over the
    /// session's first reply, which says "Passkeys" too: 04-approval-a's conversation.)
    static func bestFirst(_ chats: [PhoneSearch.Chat], _ words: String) -> [PhoneSearch.Chat] {
        let whole = "\\b" + NSRegularExpression.escapedPattern(for: words) + "\\b"
        func scored(_ chat: PhoneSearch.Chat) -> Bool {
            chat.snippet.lowercased().range(of: whole, options: .regularExpression) != nil
        }
        return chats.enumerated().sorted { a, b in
            let (wholeA, wholeB) = (scored(a.element), scored(b.element))
            if wholeA != wholeB { return wholeA }
            let (atA, atB) = (a.element.at ?? .distantPast, b.element.at ?? .distantPast)
            if atA != atB { return atA > atB }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// The demo sessions whose conversation is their own (DemoBackend.view).
    static let ownWords: Set<Int> = [5, 6, 11]

    /// The askeden project's files the demo's search knows (its passkey sign-in, the
    /// session "Passkey sign-in" works on), besides the sample shop's (demoFiles).
    static let askedenFiles = [
        "worker/src/auth/passkey.ts", "migrations/0042_passkeys.sql", "worker/src/auth/passkey.test.ts", "docs/passkeys.md",
        "worker/src/auth/store.ts", "web/chat/sign-in.js",
    ]

    /// Their lines that the demo's code search finds, in the order a git grep gives them.
    static let askedenLines: [(path: String, line: Int, text: String)] = [
        ("worker/src/auth/passkey.ts", 18, "export async function verifyPasskey(req) {"),
        ("web/chat/sign-in.js", 112, "if (canUsePasskeys()) showButton();"),
        ("worker/src/auth/passkey.ts", 31, "  const passkey = await PasskeyStore.find(req.credentialId);"),
        ("worker/src/auth/store.ts", 7, "export class PasskeyStore {"),
        ("migrations/0042_passkeys.sql", 1, "CREATE TABLE passkeys ("),
        ("worker/src/auth/passkey.test.ts", 4, "test('a passkey signs in', async () => {"),
    ]

    static let demoSymbols: [(name: String, kind: String, path: String, line: Int)] = [
        ("verifyPasskey", "function", "worker/src/auth/passkey.ts", 18),
        ("PasskeyStore", "class", "worker/src/auth/store.ts", 7),
        ("renew", "function", "src/checkout/session.ts", 2),
        ("Session", "interface", "src/checkout/session.ts", 1),
        ("CartSheet", "function", "src/ui/CartSheet.tsx", 3),
        ("Button", "function", "src/ui/Button.tsx", 2),
        ("cartTotal", "function", "src/checkout/cart.ts", 4),
    ]

    /// A message's words around the first match, at most about 120 characters.
    static func snippet(_ text: String, _ words: String) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        // (A short message whole, as the Mac's snippet_around gives it.)
        guard flat.count > 120, let hit = flat.lowercased().range(of: words) else { return String(flat.prefix(120)) }
        let at = flat.distance(from: flat.startIndex, to: hit.lowerBound)
        var start = flat.index(flat.startIndex, offsetBy: max(0, at - 40))
        // From a word's start (not "…ck. Reading").
        while start > flat.startIndex, start < hit.lowerBound, flat[flat.index(before: start)] != " " { start = flat.index(after: start) }
        let end = flat.index(start, offsetBy: min(120, flat.distance(from: start, to: flat.endIndex)))
        return (start > flat.startIndex ? "…" : "") + flat[start..<end] + (end < flat.endIndex ? "…" : "")
    }
}
