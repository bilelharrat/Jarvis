import SwiftUI

/// Search over the iPhone's whole screen, from the list's field (the redesign's 2 A,
/// 02-search-a, a-2 and a-3; the owner's pick, 2026-11-11). The field at the top beside a
/// close circle. Before anything is typed, the recent sessions with what they're doing; then
/// the Mac's ⌘K answer in its groups (Sessions, Chats, Files, Code, Symbols), two rows a group
/// with Show all, the typed words marked in yellow (in a chat's words and a line of code too),
/// and "Searching…" on the title of a group still being searched, so whatever already came
/// can be tapped. A session or a chat opens its session; a file, a line or a symbol keeps the
/// search to its project, whose sessions then show (the iPhone has no file view yet).
///
/// A key redraws the field alone: the results follow the words once the typing pauses
/// (SessionSearch.words) and the Mac's answer, and their rows are Equatable.
struct SearchScreen: View {
    @Environment(EdenCodeStore.self) private var store
    @FocusState private var typing: Bool
    @State private var dictation = Dictation()

    var body: some View {
        let _ = BodyCount.tick("SearchScreen")
        let search = store.search
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                DrawerSearchField(search: search, focus: $typing, grows: true)
                Button { close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: min(UIFontMetrics.default.scaledValue(for: 17), 24), weight: .semibold))
                        .foregroundStyle(EdenTheme.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(PressScale(scale: 0.94))
                .gGlass(Circle(), interactive: true)
                .accessibilityLabel("Close search")
            }
            .padding(.horizontal, 16)
            .padding(.top, 5)
            .padding(.bottom, 2)
            if let project = search.project {
                SearchProjectChip(project: project, search: search)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
            }
            if let problem = dictation.problem {
                Text(problem).font(.eden(size: 12)).foregroundStyle(EdenTheme.failInk).padding(.horizontal, 28).padding(.top, 4)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    StoreProblemBanner().padding(.bottom, 6)
                    if search.active {
                        SearchFoundList()
                    } else {
                        SearchRecentList()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .background { EdenBackground() }
        // (Over the whole screen: VoiceOver stays in it, as in a sheet. The modal trait is an
        // element's: on the stack alone it went to two of its pieces (its background and the
        // field's magnifier, two modal elements of their own), so the screen is one container.)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onAppear {
            typing = true
            Task {
                // (A field that came in with the screen can miss the first ask.)
                try? await Task.sleep(for: .milliseconds(250))
                if !typing { typing = true }
            }
            if store.searchListens { Task { await dictation.start() } }
        }
        .onDisappear { dictation.stop() }
        .onChange(of: dictation.heard) { _, heard in if !heard.isEmpty { search.text = heard } }
    }

    private func close() {
        dictation.stop()
        typing = false
        store.search.reset()
        store.searching = false
    }
}

// MARK: - Before anything is typed

/// "Recent": the sessions, the ones at work first (02-search-a-2), each with what it's doing
/// when that's worth a word (Working, Needs your OK, Failed) and the open one lit.
struct SearchRecentList: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let _ = BodyCount.tick("SearchRecentList")
        let home = store.home
        let recent = SearchResults.recent(home)
        FoundHeader(title: "Recent", first: true)
        if recent.isEmpty, store.loaded {
            Text("No sessions yet.")
                .font(.eden(size: 15)).foregroundStyle(EdenTheme.muted)
                .padding(.horizontal, 12).padding(.vertical, 8)
        }
        ForEach(recent) { session in
            FoundSessionRow(id: session.id, title: session.title, project: session.project,
                            status: home.needsYou(session) ? .needsYou : session.status,
                            words: "", selected: session.id == store.openSession)
                .equatable()
        }
    }
}

// MARK: - The results

/// What the search found for the words, grouped as ⌘K groups it.
struct SearchFoundList: View {
    @Environment(EdenCodeStore.self) private var store
    /// The groups opened with Show all, for the words they were opened for (new words close
    /// them again: two rows each).
    @State private var opened: (words: String, groups: Set<SearchGroup>) = ("", [])

    var body: some View {
        let _ = BodyCount.tick("SearchFoundList")
        let search = store.search
        let results = SearchResults.of(search, home: store.home)
        // A project's sessions with nothing typed: the whole list, not two of it.
        let everything = search.words.isEmpty
        let open = opened.words == search.words ? opened.groups : []
        let live = Dictionary(store.home.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let why: SearchResults.Note? = results.note == .offline || results.note == .olderMac ? results.note : nil
        if let why {
            SearchNoteRow(note: why)
        }
        if results.shown.isEmpty && !results.waiting {
            Text(emptyLine(search))
                .font(.eden(size: 15)).foregroundStyle(EdenTheme.muted)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .fixedSize(horizontal: false, vertical: true)
        }
        ForEach(Array(results.shown.enumerated()), id: \.element) { index, group in
            let all = everything || open.contains(group)
            let total = results.count(group)
            // (A project's whole list has no Show all, nor a Show less that can't show less.)
            FoundHeader(title: group.title, group: group, first: index == 0 && why == nil, count: everything ? 0 : total,
                        busy: results.pending.contains(group), open: all) {
                toggle(group, words: search.words, open: open)
            }
            let shown = all ? total : min(total, 2)
            switch group {
            case .sessions:
                ForEach(results.sessions.prefix(shown), id: \.rowID) { found in
                    let now = live[found.id]
                    let status = now.map { store.home.needsYou($0) ? .needsYou : $0.status } ?? found.status
                    let reason = Self.says(found.title, found.project, results.words) ? "" : found.snippet
                    FoundSessionRow(id: found.id, title: found.title, project: found.project, status: status, snippet: reason,
                                    words: results.words, selected: found.id == store.openSession)
                        .equatable()
                }
            case .chats:
                ForEach(results.chats.prefix(shown)) { chat in
                    FoundChatRow(chat: chat, words: results.words)
                        .equatable()
                }
            case .files:
                ForEach(results.files.prefix(shown)) { file in
                    FoundFileRow(file: file, words: results.words)
                        .equatable()
                }
            case .code:
                ForEach(results.code.prefix(shown)) { line in
                    FoundCodeRow(code: line, words: results.words)
                        .equatable()
                }
            case .symbols:
                ForEach(results.symbols.prefix(shown)) { symbol in
                    FoundSymbolRow(symbol: symbol, words: results.words)
                        .equatable()
                }
            }
            if results.cut.contains(group) {
                Text("Your Mac stopped searching \(group.what) at its time limit. Type more to narrow it.")
                    .font(.eden(size: 13)).foregroundStyle(EdenTheme.muted)
                    .padding(.horizontal, 12).padding(.top, 2).padding(.bottom, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        if results.waiting {
            SearchingRow()
        }
    }

    private func toggle(_ group: SearchGroup, words: String, open: Set<SearchGroup>) {
        var groups = open
        if groups.contains(group) { groups.remove(group) } else { groups.insert(group) }
        withAnimation(.easeOut(duration: 0.2)) { opened = (words, groups) }
    }

    private func emptyLine(_ search: SessionSearch) -> String {
        if search.words.isEmpty, let project = search.project { return "No sessions in \(project) on this iPhone." }
        return search.project.map { "Nothing in \($0) matches “\(search.words)”." } ?? "Nothing matches “\(search.words)”."
    }

    /// Whether a session's name or project has a typed word (then its row needs no other
    /// line to say why it was found).
    static func says(_ title: String, _ project: String, _ words: String) -> Bool {
        !SearchMarks.ranges(of: words, in: title).isEmpty || !SearchMarks.ranges(of: words, in: project).isEmpty
    }
}

/// A group's title (in the AA grey of the list's headings), and on its right "Show all N" or,
/// while the group is still being searched, "Searching…" where Show all goes once it's in.
struct FoundHeader: View {
    var title: String
    var group: SearchGroup?
    var first = false
    var count = 0
    var busy = false
    var open = false
    var toggle: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let big = typeSize.isAccessibilitySize
        let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                         : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            Text(title)
                .font(.eden(size: 13, weight: .semibold))
                .foregroundStyle(EdenTheme.muted)
                .accessibilityAddTraits(.isHeader)
            if !big { Spacer(minLength: 8) }
            if busy {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    // (On the words' line: the ring sits as their letters do.)
                    Spinner(size: 12).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1.5 }
                    Text("Searching…")
                }
                .font(.eden(size: 13))
                .foregroundStyle(EdenTheme.muted)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Still searching \(group?.what ?? title.lowercased())")
                .accessibilityAddTraits(.updatesFrequently)
            } else if count > 2 {
                Button(action: toggle) {
                    Text(open ? "Show less" : "Show all \(count)")
                        .font(.eden(size: 13))
                        .foregroundStyle(EdenTheme.accent)
                        .padding(.vertical, 14)
                        .padding(.horizontal, 8)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -14)
                .padding(.horizontal, -8)
                .accessibilityLabel(open ? "Show fewer \(group?.noun ?? title.lowercased())" : "Show all \(count) \(group?.noun ?? title.lowercased())")
            }
        }
        .padding(EdgeInsets(top: first ? 10 : 14, leading: 12, bottom: 4, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Searching your Mac…" where its answer's rows will come (nothing for these words yet).
struct SearchingRow: View {
    var body: some View {
        HStack(spacing: 8) {
            Spinner(size: 13)
            Text("Searching your Mac…").fixedSize(horizontal: false, vertical: true)
        }
        .font(.eden(size: 13))
        .foregroundStyle(EdenTheme.muted)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

// MARK: - The rows

/// What a result does when it's tapped: opens its session, or keeps the search to its project.
/// (A value, not a closure: a row holding a closure is never the same row twice to SwiftUI,
/// which drew every row again when "Searching…" came, 2026-11-11.)
enum FoundTap: Equatable {
    case session(Int)
    case project(String)
}

/// A row: the drawer's rows at full width (16 pt name, 13 pt line under it), one button with
/// its own words for VoiceOver, lit under the finger and when it's the open session.
private struct FoundRow<Content: View>: View {
    var label: String
    var hint: String
    var selected = false
    var tap: FoundTap
    @ViewBuilder var content: Content
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let _ = BodyCount.tick("FoundRow")
        Button {
            switch tap {
            case .session(let id): store.open(session: id)
            case .project(let project): store.search.choose(project: project)
            }
        } label: {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(FoundRowStyle(selected: selected))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct FoundRowStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { FoundRowLight(selected: selected, pressed: configuration.isPressed) }
    }
}

/// The open session's glass (02-search-a-2's first row), or a tint under the finger.
private struct FoundRowLight: View {
    var selected: Bool
    var pressed: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if selected {
            shape
                .fill(dark ? Color.white.opacity(pressed ? 0.16 : 0.12) : Color.white.opacity(pressed ? 0.7 : 0.55))
                .overlay {
                    shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.15 : 1), location: 0), .init(color: .clear, location: 0.1)],
                                                      startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
        } else if pressed {
            shape.fill(dark ? Color.white.opacity(0.08) : Color.white.opacity(0.45))
        }
    }
}

/// A session: its name, then its project and, when it's worth a word, what it's doing, in
/// that status's ink (Working blue, Needs your OK orange, Failed red); a spinner or a dot on
/// the right for those. Under them, why it was found when its name doesn't say.
struct FoundSessionRow: View, Equatable {
    var id: Int
    var title: String
    var project: String
    var status: CodeStatus
    var snippet = ""
    var words: String
    var selected = false
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.title == b.title && a.project == b.project && a.status == b.status && a.snippet == b.snippet
            && a.words == b.words && a.selected == b.selected
    }

    /// Only Working, Needs your OK and Failed say so (02-search-a-2): the rest show their project.
    static func word(_ status: CodeStatus) -> String? {
        switch status {
        case .working, .needsYou, .failed: GStatus.word(status)
        default: nil
        }
    }

    var body: some View {
        let word = Self.word(status)
        let line = [project, word ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        let big = typeSize.isAccessibilitySize
        FoundRow(label: ["Session: \(title)", line, snippet].filter { !$0.isEmpty }.joined(separator: ". "),
                 hint: "Opens the session", selected: selected, tap: .session(id)) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    MarkedText(text: title, words: words)
                        .font(.eden(size: 16)).foregroundStyle(EdenTheme.ink).lineLimit(big ? 4 : 1)
                    if !line.isEmpty {
                        Text(line)
                            .font(.eden(size: 13))
                            .foregroundStyle(word == nil ? EdenTheme.muted : GStatus.ink(status))
                            .lineLimit(big ? 4 : 1)
                    }
                    if !snippet.isEmpty {
                        MarkedText(text: snippet, words: words)
                            .font(.eden(size: 13)).foregroundStyle(EdenTheme.muted).lineLimit(big ? 6 : 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                mark.padding(.trailing, 4)
            }
        }
    }

    @ViewBuilder private var mark: some View {
        switch status {
        case .working: Spinner(size: 14)
        case .needsYou: Circle().fill(EdenTheme.orange).frame(width: 10, height: 10).accessibilityHidden(true)
        case .failed: Circle().fill(EdenTheme.red).frame(width: 10, height: 10).accessibilityHidden(true)
        default: EmptyView()
        }
    }
}

/// A message that matches: its session's name and when, then the message, after who wrote it
/// ("You:", "Eden Code:"), with the typed words marked.
struct FoundChatRow: View, Equatable {
    var chat: PhoneSearch.Chat
    var words: String
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool { a.chat == b.chat && a.words == b.words }

    var body: some View {
        let when = HomeTime.ago(chat.at)
        let big = typeSize.isAccessibilitySize
        let said = [chat.who, chat.snippet].filter { !$0.isEmpty }.joined(separator: " ")
        FoundRow(label: ["Chat in \(chat.title)", said, when].filter { !$0.isEmpty }.joined(separator: ". "),
                 hint: "Opens the session", tap: .session(chat.session)) {
            VStack(alignment: .leading, spacing: 2) {
                let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                 : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    Text(chat.title).font(.eden(size: 16)).foregroundStyle(EdenTheme.ink).lineLimit(big ? 4 : 1)
                    if !big { Spacer(minLength: 4) }
                    if !when.isEmpty { Text(when).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted).lineLimit(1) }
                }
                if !chat.snippet.isEmpty {
                    MarkedText(text: chat.snippet, words: words, lead: chat.who)
                        .font(.eden(size: 14)).foregroundStyle(EdenTheme.ink2).lineLimit(big ? 8 : 2)
                }
            }
        }
    }
}

/// A file whose name matches: its name (marked), then its folder and project.
struct FoundFileRow: View, Equatable {
    var file: PhoneSearch.File
    var words: String
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool { a.file == b.file && a.words == b.words }

    var body: some View {
        let name = (file.path as NSString).lastPathComponent
        let folder = (file.path as NSString).deletingLastPathComponent
        let big = typeSize.isAccessibilitySize
        FoundRow(label: "File \(file.path)" + (file.project.isEmpty ? "" : ", in \(file.project)"),
                 hint: "Shows \(file.project.isEmpty ? "its project" : file.project)’s sessions", tap: .project(file.project)) {
            VStack(alignment: .leading, spacing: 2) {
                MarkedText(text: name, words: words)
                    .font(.eden(size: 15, design: .monospaced)).foregroundStyle(EdenTheme.ink).lineLimit(big ? 3 : 1)
                Text([folder, file.project].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.eden(size: 12, design: .monospaced)).foregroundStyle(EdenTheme.muted)
                    .lineLimit(big ? 3 : 1).truncationMode(.head)
            }
        }
    }
}

/// A line of code that matches: where it is (path:line), then the line, from just before its
/// first match when that's far along, with the words marked.
struct FoundCodeRow: View, Equatable {
    var code: PhoneSearch.Code
    var words: String
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool { a.code == b.code && a.words == b.words }

    var body: some View {
        let line = code.text.trimmingCharacters(in: .whitespaces)
        let text = SearchMarks.window(line, words: words)
        let big = typeSize.isAccessibilitySize
        FoundRow(label: "Code in \(code.path), line \(code.line)" + (code.project.isEmpty ? "" : ", in \(code.project)") + ": \(line.prefix(200))",
                 hint: "Shows \(code.project.isEmpty ? "its project" : code.project)’s sessions", tap: .project(code.project)) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(code.path):\(code.line)")
                    .font(.eden(size: 12, design: .monospaced)).foregroundStyle(EdenTheme.muted)
                    .lineLimit(big ? 3 : 1).truncationMode(.head)
                MarkedText(text: text, words: words)
                    .font(.eden(size: 13.5, design: .monospaced)).foregroundStyle(EdenTheme.ink).lineLimit(big ? 4 : 1)
            }
        }
    }
}

/// A function, class… whose name matches: ⌘K's mark (ƒ, ◈), the name, its kind, and where.
struct FoundSymbolRow: View, Equatable {
    var symbol: PhoneSearch.Symbol
    var words: String
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool { a.symbol == b.symbol && a.words == b.words }

    var body: some View {
        let big = typeSize.isAccessibilitySize
        FoundRow(label: [symbol.kind.isEmpty ? "Symbol" : symbol.kind.capitalized, symbol.name].joined(separator: " ")
                    + " in \(symbol.path), line \(symbol.line)" + (symbol.project.isEmpty ? "" : ", in \(symbol.project)"),
                 hint: "Shows \(symbol.project.isEmpty ? "its project" : symbol.project)’s sessions", tap: .project(symbol.project)) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(symbol.mark).font(.eden(size: 14, weight: .semibold)).foregroundStyle(EdenTheme.accent)
                        .frame(minWidth: 12, alignment: .leading)
                    MarkedText(text: symbol.name, words: words)
                        .font(.eden(size: 15, weight: .semibold, design: .monospaced)).foregroundStyle(EdenTheme.ink)
                        .lineLimit(big ? 3 : 1)
                    if !symbol.kind.isEmpty && !big {
                        Text(symbol.kind).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted).lineLimit(1).layoutPriority(-1)
                    }
                }
                Text((big && !symbol.kind.isEmpty ? symbol.kind + " · " : "") + "\(symbol.path):\(symbol.line)")
                    .font(.eden(size: 12, design: .monospaced)).foregroundStyle(EdenTheme.muted)
                    .lineLimit(big ? 3 : 1).truncationMode(.head)
                    .padding(.leading, 20)
            }
        }
    }
}

// MARK: - The typed words, marked

/// Where the search marks the typed words in a text (any case, any accents), and how.
enum SearchMarks {
    /// The marks' yellow (⌘K's on the Mac), and the marked words' ink in the dark.
    static let lightFill = Color(red: 1, green: 224 / 255, blue: 110 / 255).opacity(0.8)
    static let darkFill = Color(red: 1, green: 214 / 255, blue: 10 / 255).opacity(0.24)
    static let darkInk = Color(red: 1, green: 214 / 255, blue: 10 / 255)

    /// Each typed word wherever it is in the text; a word of one letter only where a word
    /// starts (not every "a"). Overlapping ones are one mark.
    static func ranges(of words: String, in text: String) -> [Range<String.Index>] {
        let parts = Set(words.split(whereSeparator: \.isWhitespace).map(String.init))
        guard !parts.isEmpty, !text.isEmpty else { return [] }
        var found: [Range<String.Index>] = []
        for part in parts {
            var from = text.startIndex
            while from < text.endIndex,
                  let hit = text.range(of: part, options: [.caseInsensitive, .diacriticInsensitive], range: from..<text.endIndex) {
                let starts = hit.lowerBound == text.startIndex || {
                    let before = text[text.index(before: hit.lowerBound)]
                    return !(before.isLetter || before.isNumber)
                }()
                if part.count > 1 || starts { found.append(hit) }
                from = hit.upperBound
            }
        }
        found.sort { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = []
        for range in found {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    /// A line whose first mark ends past what a row's one line shows (about 38 characters of
    /// code on an iPhone), from a little before the mark ("…" in front); a very long line is
    /// cut short.
    static func window(_ text: String, words: String, fits: Int = 38, before: Int = 12, most: Int = 400) -> String {
        guard let first = ranges(of: words, in: text).first,
              text.distance(from: text.startIndex, to: first.upperBound) > fits,
              text.distance(from: text.startIndex, to: first.lowerBound) > before
        else { return String(text.prefix(most)) }
        let start = text.index(first.lowerBound, offsetBy: -before)
        return "…" + String(text[start...].prefix(most))
    }

    /// The text with its marks (SearchMark, drawn by SearchMarkRenderer), after `lead` in
    /// grey ("You:"); the marked words in `ink` when there's one (the dark's yellow).
    static func text(_ text: String, words: String, lead: String = "", ink: Color? = nil) -> Text {
        var out = lead.isEmpty ? Text(verbatim: "") : Text(verbatim: lead + " ").foregroundStyle(EdenTheme.muted)
        var at = text.startIndex
        for mark in ranges(of: words, in: text) {
            if at < mark.lowerBound { out = Text("\(out)\(Text(verbatim: String(text[at..<mark.lowerBound])))") }
            var marked = Text(verbatim: String(text[mark])).customAttribute(SearchMark())
            if let ink { marked = marked.foregroundStyle(ink) }
            out = Text("\(out)\(marked)")
            at = mark.upperBound
        }
        if at < text.endIndex { out = Text("\(out)\(Text(verbatim: String(text[at...])))") }
        return out
    }
}

/// A run of text the search marks.
struct SearchMark: TextAttribute {}

/// Draws a rounded yellow mark behind each marked run (a plain background colour is square),
/// 2 pt wider on each side than its letters, then the text over the marks.
struct SearchMarkRenderer: TextRenderer {
    var fill: Color

    var displayPadding: EdgeInsets { EdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line where run[SearchMark.self] != nil {
                let box = run.typographicBounds.rect.insetBy(dx: -2, dy: 0)
                context.fill(Path(roundedRect: box, cornerRadius: 4, style: .continuous), with: .color(fill))
            }
        }
        for line in layout {
            context.draw(line)
        }
    }
}

/// Text with the typed words marked in yellow, as ⌘K marks them on the Mac; the font, ink and
/// line limit come from around it.
struct MarkedText: View, Equatable {
    var text: String
    var words: String
    var lead = ""
    @Environment(\.colorScheme) private var scheme

    static func == (a: Self, b: Self) -> Bool { a.text == b.text && a.words == b.words && a.lead == b.lead }

    var body: some View {
        let dark = scheme == .dark
        SearchMarks.text(text, words: words, lead: lead, ink: dark ? SearchMarks.darkInk : nil)
            .textRenderer(SearchMarkRenderer(fill: dark ? SearchMarks.darkFill : SearchMarks.lightFill))
    }
}
