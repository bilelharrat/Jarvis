import SwiftUI

/// The drawer's search field (G2's, the drawer's own glass well): it alone reads what's typed,
/// so a key draws it and the results, never the drawer around them. The keyboard's Search key
/// asks the Mac at once.
struct DrawerSearchField: View {
    let search: SessionSearch
    /// The field has the keyboard (the drawer gives the results its room only then).
    var focus: FocusState<Bool>.Binding
    /// The iPhone's full-screen search: the field grows with the text, and at the largest
    /// sizes its prompt is just "Search" (the long one was cut short there).
    var grows = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("DrawerSearchField")
        @Bindable var search = search
        let dark = scheme == .dark
        let prompt = grows && typeSize.isAccessibilitySize ? "Search" : "Search sessions, chats and code"
        HStack(spacing: 8) {
            SearchGlyph()
                .stroke(EdenTheme.chevron, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            TextField("", text: $search.text, prompt: Text(prompt).foregroundStyle(EdenTheme.muted))
                // (A field is one line: past AX3 its words were cut at the top and bottom. The
                // results under it go on growing.)
                .font(.system(size: min(EdenType.scaled(16), EdenType.scaled(16, at: .accessibilityExtraLarge))))
                .foregroundStyle(EdenTheme.ink)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused(focus)
                .onSubmit { search.submit() }
                .accessibilityLabel("Search sessions, chats and code")
            if !search.text.isEmpty {
                // (On the iPhone's screen a 44 pt target over the same 28 by 40 of the field.)
                let target: CGFloat = grows ? 44 : 0
                Button { search.text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.eden(size: 15))
                        .foregroundStyle(EdenTheme.chevron)
                        .frame(width: max(28, target), height: max(40, target))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, grows ? -8 : 0)
                .padding(.vertical, grows ? -2 : 0)
                .accessibilityLabel("Clear the search")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, search.text.isEmpty ? 12 : 4)
        .frame(minHeight: 40, maxHeight: grows ? nil : 40)
        .background(dark ? Color.white.opacity(0.08) : Color.white.opacity(0.5), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.12 : 1), location: 0), .init(color: .clear, location: 0.12)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

/// The project the search keeps to (a file, a line of code or a symbol was tapped), and ✕.
struct SearchProjectChip: View {
    let project: String
    let search: SessionSearch

    var body: some View {
        Button { if SwipeGuard.allowsTap() { search.choose(project: nil) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.eden(size: 12, weight: .semibold))
                Text(project).font(.eden(size: 13, weight: .semibold)).lineLimit(1)
                Image(systemName: "xmark").font(.eden(size: 10, weight: .bold))
            }
            .foregroundStyle(EdenTheme.ink2)
            .padding(.horizontal, 12)
            .frame(minHeight: 30)
            .background(EdenTheme.fill.opacity(0.8), in: .capsule)
            // (A 44 pt target around the 30 pt chip.)
            .padding(.vertical, 7)
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .padding(.vertical, -7)
        .accessibilityLabel("Only \(project)")
        .accessibilityHint("Searches every project again")
    }
}

/// What a search found, grouped as the Mac's ⌘K groups it: Sessions, Chats, Files, Code,
/// Symbols. A session or a chat opens its session; a file, a line or a symbol keeps the search
/// to its project (the iPhone has no file view of its own), whose sessions then show.
struct SearchResultsView: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let _ = BodyCount.tick("SearchResultsView")
        let search = store.search
        let results = SearchResults.of(search, home: store.home)
        if let note = results.note {
            SearchNoteRow(note: note)
        }
        if results.isEmpty && results.note != .searching {
            Text(emptyLine(search))
                .font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                .padding(12)
        }
        ForEach(Array(results.groups.enumerated()), id: \.element) { index, group in
            SearchGroupHeader(title: group, first: index == 0 && results.note == nil)
            switch group {
            case "Sessions":
                ForEach(results.sessions, id: \.rowID) { session in
                    SearchSessionRow(session: session, local: results.local, current: session.id == store.openSession) {
                        store.open(session: session.id)
                    }
                }
            case "Chats":
                ForEach(results.chats) { chat in
                    SearchChatRow(chat: chat) { store.open(session: chat.session) }
                }
            case "Files":
                ForEach(results.files) { file in
                    SearchFileRow(file: file) { search.choose(project: file.project) }
                }
            case "Code":
                ForEach(results.code) { line in
                    SearchCodeRow(code: line) { search.choose(project: line.project) }
                }
            default:
                ForEach(results.symbols) { symbol in
                    SearchSymbolRow(symbol: symbol) { search.choose(project: symbol.project) }
                }
            }
        }
    }

    private func emptyLine(_ search: SessionSearch) -> String {
        if search.words.isEmpty, let project = search.project { return "No sessions in \(project) on this iPhone." }
        return search.project.map { "Nothing in \($0) matches “\(search.words)”." } ?? "Nothing matches “\(search.words)”."
    }
}

/// A group's title (G2's "Today" style, in the AA grey the drawer's day headings use).
struct SearchGroupHeader: View {
    var title: String
    var first: Bool

    var body: some View {
        Text(title)
            .font(.eden(size: 13, weight: .semibold))
            .foregroundStyle(EdenTheme.muted)
            .padding(EdgeInsets(top: first ? 10 : 14, leading: 12, bottom: 4, trailing: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// "Searching…", or why the titles on this iPhone show instead.
struct SearchNoteRow: View {
    var note: SearchResults.Note

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            switch note {
            case .searching:
                Spinner(size: 13).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
            case .offline:
                Image(systemName: "wifi.slash").accessibilityHidden(true)
            case .olderMac, .cutShort:
                Image(systemName: "info.circle").accessibilityHidden(true)
            case .unpaired:
                Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            }
            Text(Self.words(note))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.eden(size: 13))
        .foregroundStyle(EdenTheme.muted)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(note == .searching ? .updatesFrequently : [])
    }

    static func words(_ note: SearchResults.Note) -> String {
        switch note {
        case .searching: "Searching your Mac…"
        case .offline: "Can’t reach your Mac. These are the session names on this iPhone that match."
        case .olderMac: "Eden Code on your Mac can’t search yet: update it there. These are the session names on this iPhone that match."
        case .unpaired: "Your Mac doesn’t know this iPhone anymore: pair it again in Settings. These are the session names on this iPhone that match."
        case .cutShort: "Your Mac stopped searching the code at its time limit. Type more to narrow it."
        }
    }
}

/// The rows: G2's drawer rows (16 pt name, 13 pt line under it), each one button with its own
/// words for VoiceOver.
private struct SearchRow<Content: View>: View {
    var label: String
    var hint: String
    var selected = false
    var action: () -> Void
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // (A swipe that shuts the drawer from a result isn't a tap on it, as with the drawer's
        // own rows: SwipeGuard. Without it the swipe opened the result's session.)
        Button { if SwipeGuard.allowsTap() { action() } } label: {
            VStack(alignment: .leading, spacing: 2) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(scheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.55))
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct SearchSessionRow: View, Equatable {
    var session: PhoneSearch.Session
    /// From this iPhone's own list (the status there is the drawer's).
    var local: Bool
    var current: Bool
    var action: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.session == b.session && a.local == b.local && a.current == b.current }

    var body: some View {
        let word = GStatus.word(session.status)
        let line = [session.project, session.status == .unknown ? "" : word].filter { !$0.isEmpty }.joined(separator: " · ")
        SearchRow(label: ["Session: \(session.title)", line, session.snippet].filter { !$0.isEmpty }.joined(separator: ". "),
                  hint: "Opens the session", selected: current, action: action) {
            Text(session.title).font(.eden(size: 16)).foregroundStyle(EdenTheme.ink).lineLimit(1)
            if !line.isEmpty {
                Text(line).font(.eden(size: 13)).foregroundStyle(session.status == .unknown ? EdenTheme.muted : GStatus.ink(session.status)).lineLimit(1)
            }
            if !session.snippet.isEmpty {
                Text(session.snippet).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted).lineLimit(2)
            }
        }
    }
}

struct SearchChatRow: View, Equatable {
    var chat: PhoneSearch.Chat
    var action: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.chat == b.chat }

    private var when: String {
        guard let at = chat.at else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: min(at, Date()), relativeTo: Date())
    }

    var body: some View {
        let when = when
        SearchRow(label: ["Chat in \(chat.title)", chat.snippet, when].filter { !$0.isEmpty }.joined(separator: ". "),
                  hint: "Opens the session", action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(chat.title).font(.eden(size: 16)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                Spacer(minLength: 4)
                if !when.isEmpty { Text(when).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted).lineLimit(1) }
            }
            if !chat.snippet.isEmpty {
                Text(chat.snippet).font(.eden(size: 14)).foregroundStyle(EdenTheme.ink2).lineLimit(2)
            }
        }
    }
}

struct SearchFileRow: View, Equatable {
    var file: PhoneSearch.File
    var action: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.file == b.file }

    var body: some View {
        let name = (file.path as NSString).lastPathComponent
        let folder = (file.path as NSString).deletingLastPathComponent
        SearchRow(label: "File \(file.path)" + (file.project.isEmpty ? "" : ", in \(file.project)"),
                  hint: "Shows \(file.project.isEmpty ? "its project" : file.project)’s sessions", action: action) {
            Text(name).font(.eden(size: 15, design: .monospaced)).foregroundStyle(EdenTheme.ink).lineLimit(1)
            Text([folder, file.project].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.eden(size: 12, design: .monospaced)).foregroundStyle(EdenTheme.muted).lineLimit(1).truncationMode(.head)
        }
    }
}

struct SearchCodeRow: View, Equatable {
    var code: PhoneSearch.Code
    var action: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.code == b.code }

    var body: some View {
        let text = code.text.trimmingCharacters(in: .whitespaces)
        SearchRow(label: "Code in \(code.path), line \(code.line)" + (code.project.isEmpty ? "" : ", in \(code.project)") + ": \(text)",
                  hint: "Shows \(code.project.isEmpty ? "its project" : code.project)’s sessions", action: action) {
            Text("\(code.path):\(code.line)")
                .font(.eden(size: 12, design: .monospaced)).foregroundStyle(EdenTheme.muted).lineLimit(1).truncationMode(.head)
            Text(text).font(.eden(size: 14, design: .monospaced)).foregroundStyle(EdenTheme.ink).lineLimit(2)
        }
    }
}

struct SearchSymbolRow: View, Equatable {
    var symbol: PhoneSearch.Symbol
    var action: () -> Void

    static func == (a: Self, b: Self) -> Bool { a.symbol == b.symbol }

    var body: some View {
        SearchRow(label: [symbol.kind.isEmpty ? "Symbol" : symbol.kind.capitalized, symbol.name].joined(separator: " ")
                    + " in \(symbol.path), line \(symbol.line)" + (symbol.project.isEmpty ? "" : ", in \(symbol.project)"),
                  hint: "Shows \(symbol.project.isEmpty ? "its project" : symbol.project)’s sessions", action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(symbol.mark).font(.eden(size: 14, weight: .semibold)).foregroundStyle(EdenTheme.accent)
                Text(symbol.name).font(.eden(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                if !symbol.kind.isEmpty {
                    Text(symbol.kind).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted).lineLimit(1)
                }
            }
            Text("\(symbol.path):\(symbol.line)")
                .font(.eden(size: 12, design: .monospaced)).foregroundStyle(EdenTheme.muted).lineLimit(1).truncationMode(.head)
        }
    }
}
