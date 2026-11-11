import Foundation

/// The demo's search: the Mac's answer, made from the demo's own sessions, messages and its
/// sample project's files (nothing reaches a Mac). As the Mac: sessions whose title, project
/// or messages have the words, newest first; the messages; the files, lines and symbols.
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
            for entry in said { chats.append(PhoneSearch.Chat(session: session.id, title: session.title, snippet: Self.snippet(entry.text, words), at: session.updatedAt)) }
            if session.title.lowercased().contains(words) || session.project.lowercased().contains(words) || !said.isEmpty {
                found.append(summary(session, said.first.map { Self.snippet($0.text, words) } ?? ""))
            }
        }
        let place = project ?? "askeden"
        let files = Self.demoFiles.filter { $0.lowercased().contains(words) }.map { PhoneSearch.File(project: place, path: $0) }
        var code: [PhoneSearch.Code] = []
        for path in Self.demoFiles {
            for (n, line) in Self.demoFile(path).split(separator: "\n", omittingEmptySubsequences: false).enumerated()
            where line.lowercased().contains(words) {
                code.append(PhoneSearch.Code(project: place, path: path, line: n + 1, text: String(line)))
            }
        }
        let symbols = Self.demoSymbols.filter { $0.name.lowercased().contains(words) }
            .map { PhoneSearch.Symbol(project: place, name: $0.name, kind: $0.kind, path: $0.path, line: $0.line) }
        return PhoneSearch(q: q, sessions: Array(found.prefix(limit)), chats: Array(chats.prefix(limit)), files: Array(files.prefix(limit)),
                           code: Array(code.prefix(limit)), symbols: Array(symbols.prefix(limit)))
    }

    /// The demo sessions whose conversation is their own (DemoBackend.view).
    static let ownWords: Set<Int> = [5, 6, 11]

    static let demoSymbols: [(name: String, kind: String, path: String, line: Int)] = [
        ("renew", "function", "src/checkout/session.ts", 2),
        ("Session", "interface", "src/checkout/session.ts", 1),
        ("CartSheet", "function", "src/ui/CartSheet.tsx", 3),
        ("Button", "function", "src/ui/Button.tsx", 2),
        ("cartTotal", "function", "src/checkout/cart.ts", 4),
    ]

    /// A message's words around the first match, at most about 120 characters.
    static func snippet(_ text: String, _ words: String) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard let hit = flat.lowercased().range(of: words) else { return String(flat.prefix(120)) }
        let at = flat.distance(from: flat.startIndex, to: hit.lowerBound)
        var start = flat.index(flat.startIndex, offsetBy: max(0, at - 40))
        // From a word's start (not "…ck. Reading").
        while start > flat.startIndex, start < hit.lowerBound, flat[flat.index(before: start)] != " " { start = flat.index(after: start) }
        let end = flat.index(start, offsetBy: min(120, flat.distance(from: start, to: flat.endIndex)))
        return (start > flat.startIndex ? "…" : "") + flat[start..<end] + (end < flat.endIndex ? "…" : "")
    }
}
