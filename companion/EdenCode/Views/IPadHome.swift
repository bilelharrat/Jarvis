import SwiftUI
import UIKit

/// The iPad at full width (a regular size class), laid out like the Mac's Eden Code window: the
/// sessions in a sidebar that stays, the session (or "What should we build?") in the middle,
/// and a pane beside it: the changes, the project's files, git, and the slash commands. The
/// iPhone keeps the G design (GHome: the drawer, ☰, Changes pushed). Sheets, cards and the
/// approval overlay are the same on both.
struct IPadHome: View {
    @Environment(EdenCodeStore.self) private var store
    @State private var sidebar = true

    static let sidebarWidth: CGFloat = 300
    static let paneWidth: CGFloat = 440
    static let minSession: CGFloat = 520
    /// The narrowest a pane gets to leave the session its width.
    static let minPane: CGFloat = 300

    /// The columns at `width`: whether the sidebar fits, and the pane's width (narrower than
    /// its 440 when the session would be under minSession: an 11-inch iPad in portrait).
    static func layout(width: CGFloat, pane: Bool) -> (sidebar: Bool, pane: CGFloat) {
        let paneWide = pane ? min(paneWidth, max(minPane, width - minSession)) : 0
        return (width - paneWide - sidebarWidth >= minSession, paneWide)
    }

    var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
        // The session keeps at least minSession wide: with a pane open on a narrower iPad (or
        // in portrait) the sidebar steps aside, and comes back when the pane shuts.
        let columns = Self.layout(width: geo.size.width, pane: store.pane != nil)
        let fits = columns.sidebar
        ZStack {
            EdenBackground()
            HStack(spacing: 0) {
                if sidebar && fits {
                    SessionDrawer()
                        .frame(width: Self.sidebarWidth)
                        .transition(.move(edge: .leading))
                }
                NavigationStack {
                    Group {
                        if let id = store.openSession {
                            SessionScreen(id: id).id(id)
                        } else {
                            NewSessionScreen()
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                if let pane = store.pane {
                    PaneColumn(pane: pane)
                        .frame(width: columns.pane)
                        .transition(.move(edge: .trailing))
                }
            }
            ApprovalOverlay()
        }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.9), value: store.pane)
        .animation(.spring(response: 0.34, dampingFraction: 0.9), value: sidebar)
        .sheet(item: $store.panel) { panel in
            PanelSheet(panel: panel)
        }
        .background { shortcuts }
        .onAppear { store.split = true }
        .onDisappear { store.split = false }
    }

    /// The Mac window's keys, with a hardware keyboard: ⌘N new session, ⌃⌘S the sidebar, ⌘1–4
    /// the panes, ⌘. stop, ⌘⇧I the Inbox.
    private var shortcuts: some View {
        Group {
            Button("New Session") { store.startNew() }.keyboardShortcut("n", modifiers: .command)
            Button("Sessions") { sidebar.toggle() }.keyboardShortcut("s", modifiers: [.command, .control])
            Button("Inbox") { store.show(.inbox) }.keyboardShortcut("i", modifiers: [.command, .shift])
            ForEach(Array(EdenCodeStore.Pane.buttons.enumerated()), id: \.element) { index, pane in
                Button(pane.title) { store.toggle(pane) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The session header's pane buttons on the iPad: the open one lit.
struct PaneButtons: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row
            HStack(spacing: 6) {
                Menu {
                    ForEach(store.panes) { pane in
                        Button { store.toggle(pane) } label: {
                            Label(pane.title, systemImage: store.pane == pane ? "checkmark" : pane.symbol)
                        }
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.eden(size: 15, weight: .semibold))
                        .foregroundStyle(EdenTheme.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .gGlass(Circle(), interactive: true)
                .accessibilityLabel("Panes")
                GCircleButton(glyph: PencilGlyph(), label: "New session") { store.startNew() }
            }
        }
    }

    private var row: some View {
        HStack(spacing: 6) {
            ForEach(EdenCodeStore.Pane.buttons) { pane in
                Button { store.toggle(pane) } label: {
                    Image(systemName: pane.symbol)
                        .font(.eden(size: 15, weight: .semibold))
                        .foregroundStyle(store.pane == pane ? .white : EdenTheme.ink)
                        .frame(width: 40, height: 40)
                        .background(store.pane == pane ? EdenTheme.accentFill : .clear, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(PressScale(scale: 0.94))
                .gGlass(Circle(), interactive: true)
                .accessibilityLabel(pane.title)
                .accessibilityAddTraits(store.pane == pane ? .isSelected : [])
            }
            GCircleButton(glyph: PencilGlyph(), label: "New session") { store.startNew() }
        }
    }
}

/// The pane beside the session: its title, a close button, and what it shows.
struct PaneColumn: View {
    let pane: EdenCodeStore.Pane
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Pane", selection: Binding(get: { pane }, set: { store.pane = $0 })) {
                    ForEach(store.panes) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Button { store.pane = nil } label: {
                    Image(systemName: "xmark").font(.eden(size: 14, weight: .semibold)).frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .foregroundStyle(EdenTheme.muted)
                .accessibilityLabel("Close the pane")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider().overlay(EdenTheme.divider)
            Group {
                if let id = store.openSession {
                    switch pane {
                    case .changes: NavigationStack { ChangesScreen(id: id) }
                    case .files: NavigationStack { FilesPane(sessionID: id) }.id(id)
                    case .git: NavigationStack { GitPane(sessionID: id) }.id(id)
                    case .commands: CommandsPane(sessionID: id).id(id)
                    case .terminal: TerminalPane(sessionID: id).id(id)
                    case .artifact:
                        if let shown = store.artifact {
                            ArtifactPane(shown: shown).id(shown.id)
                        } else {
                            ContentUnavailableView("No Artifact Open", systemImage: "sparkles.rectangle.stack",
                                                   description: Text("Tap an artifact’s card in the session to see it here."))
                        }
                    }
                } else {
                    ContentUnavailableView("No Session Open", systemImage: "sidebar.right",
                                           description: Text("Open a session from the sidebar to see its \(pane.title.lowercased()) here."))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .background {
            Rectangle()
                .fill(scheme == .dark ? Color(UIColor(hex: 0x1E2236, alpha: 0.55)) : Color.white.opacity(0.42))
                .glassEffect(.clear, in: .rect)
                .overlay(alignment: .leading) { Rectangle().fill(EdenTheme.divider).frame(width: 1) }
                .ignoresSafeArea()
        }
    }
}

// MARK: - Files

/// The session's project files, searchable, each readable (the Mac refuses ones that hold
/// credentials, and binaries): the Mac window's Files pane.
struct FilesPane: View {
    let sessionID: Int
    @Environment(EdenCodeStore.self) private var store
    @State private var files: [String]?
    @State private var query = ""
    @State private var problem: String?

    var body: some View {
        Group {
            if let files {
                let q = query.trimmingCharacters(in: .whitespaces)
                let shown = q.isEmpty ? files : files.filter { $0.localizedCaseInsensitiveContains(q) }
                VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(EdenTheme.muted)
                    TextField("Find a file", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(EdenTheme.fill, in: .rect(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                List(shown.prefix(500), id: \.self) { path in
                    NavigationLink {
                        FileTextView(sessionID: sessionID, path: path)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text((path as NSString).lastPathComponent).font(.system(.body, design: .monospaced))
                            Text((path as NSString).deletingLastPathComponent)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(EdenTheme.muted)
                                .lineLimit(1)
                                .truncationMode(.head)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay { if shown.isEmpty { ContentUnavailableView.search(text: query) } }
                }
            } else if let problem {
                ContentUnavailableView("Can’t List the Files", systemImage: "folder.badge.questionmark", description: Text(problem))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard let backend = store.backend else { return }
        do {
            let result = try await backend.action("files", session: sessionID, timeout: 25)
            files = (result["project_files"]?["files"]?.arrayValue ?? []).compactMap(\.stringValue).sorted()
        } catch {
            problem = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
        }
    }
}

/// One file's text, monospaced, scrolling both ways, with Copy.
struct FileTextView: View {
    let sessionID: Int
    let path: String
    @Environment(EdenCodeStore.self) private var store
    @State private var text: String?
    @State private var problem: String?
    @State private var truncated = false

    var body: some View {
        Group {
            if let text {
                ScrollView([.vertical, .horizontal]) {
                    Text(text)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(EdenTheme.ink)
                        .textSelection(.enabled)
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .safeAreaInset(edge: .bottom) {
                    if truncated {
                        Text("Only the start of a long file is shown.").font(.caption).foregroundStyle(EdenTheme.muted).padding(.bottom, 4)
                    }
                }
            } else if let problem {
                ContentUnavailableView("Can’t Show It", systemImage: "doc.questionmark", description: Text(problem))
            } else {
                ProgressView()
            }
        }
        .navigationTitle((path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let text {
                ToolbarItem(placement: .primaryAction) {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let backend = store.backend else { return }
        do {
            let result = try await backend.action("file", session: sessionID, ["path": .string(path)], timeout: 20)
            let content = result["file_content"]
            if let error = content?["error"]?.stringValue, !error.isEmpty {
                problem = error
            } else {
                text = content?["text"]?.stringValue ?? ""
                truncated = content?["truncated"]?.boolValue ?? false
            }
        } catch {
            problem = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
        }
    }
}

// MARK: - Git

/// The session's git: the branch, what's staged and not, staging, a commit (its message written
/// for you if you like), push, a new branch, and its pull request (drafted, opened, merged).
/// Each is the Mac window's own git panel at work.
struct GitPane: View {
    let sessionID: Int
    @Environment(EdenCodeStore.self) private var store
    @State private var git: JSONValue?
    @State private var pulls: [JSONValue] = []
    @State private var message = ""
    @State private var working: String?
    @State private var said: String?
    @State private var newBranch = ""
    @State private var askingBranch = false
    @State private var draft: PullDraft?
    @State private var confirmMerge = false

    struct PullDraft: Identifiable {
        let id = UUID()
        var title: String
        var body: String
        var base: String
    }

    var body: some View {
        List {
            if let said {
                Text(said).font(.footnote).foregroundStyle(EdenTheme.muted)
            }
            if let git, git["repo"]?.boolValue == false {
                Text("This project isn’t a git repository.").foregroundStyle(EdenTheme.muted)
            } else if let git {
                branchSection(git)
                filesSection("Staged", git["staged"]?.arrayValue ?? [], stageAll: false)
                filesSection("Not Staged", git["unstaged"]?.arrayValue ?? [], stageAll: true)
                commitSection(git)
                pullSection
                historySection(git["log"]?.arrayValue ?? [])
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await load() }
        .task { await load() }
        .alert("New Branch", isPresented: $askingBranch) {
            TextField("Name", text: $newBranch).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Create") { run("branch", ["name": .string(newBranch), "create": .bool(true)]) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $draft) { item in
            NavigationStack {
                PullDraftForm(draft: item) { title, body, base in
                    draft = nil
                    run("pr_open", ["title": .string(title), "body": .string(body), "base": .string(base), "draft": .bool(false)], timeout: 155)
                } onCancel: { draft = nil }
            }
            .edenTextSize()
        }
        .confirmationDialog("Merge this pull request?", isPresented: $confirmMerge, titleVisibility: .visible) {
            Button("Merge", role: .destructive) { run("pr_merge", [:], timeout: 125) }
        }
    }

    private func branchSection(_ git: JSONValue) -> some View {
        Section("Branch") {
            HStack {
                Label(git["branch"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "Detached", systemImage: "arrow.triangle.branch")
                    .font(.system(.body, design: .monospaced))
                Spacer()
                let ahead = git["ahead"]?.intValue ?? 0, behind = git["behind"]?.intValue ?? 0
                if ahead > 0 || behind > 0 {
                    Text("↑\(ahead) ↓\(behind)").font(.footnote.monospacedDigit()).foregroundStyle(EdenTheme.muted)
                }
            }
            HStack {
                Button("Push", systemImage: "arrow.up.circle") { run("push", [:], timeout: 130) }
                    .disabled(working != nil)
                Spacer()
                Button("New Branch", systemImage: "plus") { newBranch = ""; askingBranch = true }
            }
            .buttonStyle(.borderless)
            if let working {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(working).font(.footnote).foregroundStyle(EdenTheme.muted)
                }
            }
        }
    }

    @ViewBuilder
    private func filesSection(_ title: String, _ files: [JSONValue], stageAll: Bool) -> some View {
        if !files.isEmpty {
            Section {
                ForEach(Array(files.enumerated()), id: \.offset) { _, file in
                    HStack(spacing: 10) {
                        Text(file["code"]?.stringValue ?? "M")
                            .font(.system(.caption, design: .monospaced).weight(.bold))
                            .foregroundStyle(EdenTheme.accent)
                            .frame(width: 18)
                        Text(file["path"]?.stringValue ?? "")
                            .font(.system(.footnote, design: .monospaced))
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
            } header: {
                HStack {
                    Text("\(title) (\(files.count))")
                    Spacer()
                    Button(stageAll ? "Stage All" : "Unstage All") {
                        run("stage", stageAll ? ["all": .bool(true)] : ["all": .bool(true), "unstage": .bool(true)])
                    }
                    .font(.caption)
                }
            }
        }
    }

    private func commitSection(_ git: JSONValue) -> some View {
        let staged = git["staged"]?.arrayValue ?? []
        return Section {
            TextField("Commit message", text: $message, axis: .vertical).lineLimit(2...6)
            HStack {
                Button("Write It for Me", systemImage: "sparkles") { suggest() }.disabled(working != nil)
                Spacer()
                Button("Commit", systemImage: "checkmark.circle.fill") {
                    run("commit", ["message": .string(message)], timeout: 95) { ok in if ok { message = "" } }
                }
                .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working != nil || staged.isEmpty)
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Commit")
        } footer: {
            Text(staged.isEmpty ? "Stage changes to commit them." : "Commits what’s staged, after the Mac checks it for secrets.")
        }
    }

    private var pullSection: some View {
        Section("Pull Request") {
            if pulls.isEmpty {
                Button("Draft a Pull Request", systemImage: "arrow.triangle.pull") { draftPull() }.disabled(working != nil)
            }
            ForEach(Array(pulls.enumerated()), id: \.offset) { _, pull in
                VStack(alignment: .leading, spacing: 4) {
                    Text("#\(pull["number"]?.intValue ?? 0) \(pull["title"]?.stringValue ?? "")").font(.body.weight(.medium))
                    Text([pull["state"]?.stringValue, pull["checks"]?.stringValue.map { "checks \($0)" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(EdenTheme.muted)
                    HStack {
                        if let link = pull["url"]?.stringValue, let url = URL(string: link) {
                            Link("Open on GitHub", destination: url).font(.footnote)
                        }
                        Spacer()
                        if pull["state"]?.stringValue == "open" {
                            Button("Merge") { confirmMerge = true }.font(.footnote)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func historySection(_ log: [JSONValue]) -> some View {
        if !log.isEmpty {
            Section("Recent Commits") {
                ForEach(Array(log.prefix(10).enumerated()), id: \.offset) { _, commit in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(commit["subject"]?.stringValue ?? "").font(.footnote)
                        Text("\(String((commit["sha"]?.stringValue ?? "").prefix(7))) · \(commit["author"]?.stringValue ?? "")")
                            .font(.system(.caption2, design: .monospaced)).foregroundStyle(EdenTheme.muted)
                    }
                }
            }
        }
    }

    private func load() async {
        guard let backend = store.backend else { return }
        do {
            let state = try await backend.action("git", session: sessionID, timeout: 25)
            git = state["code_git"] ?? ["repo": false]
            let prs = try await backend.action("pr", session: sessionID, timeout: 35)
            pulls = (prs["code_prs"]?["items"]?.arrayValue ?? []).filter { $0["task_id"]?.intValue == sessionID }
        } catch {
            said = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
        }
    }

    private func run(_ action: String, _ fields: [String: JSONValue], timeout: TimeInterval = 45, then: ((Bool) -> Void)? = nil) {
        Task {
            guard let backend = store.backend else { return }
            working = "Working…"
            defer { working = nil }
            do {
                let result = try await backend.action(action, session: sessionID, fields, timeout: timeout)
                if let state = result["code_git"] { git = state }
                said = result.said.isEmpty ? nil : result.said
                then?(result.ok)
                await load()
            } catch {
                said = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
            }
        }
    }

    private func suggest() {
        Task {
            guard let backend = store.backend else { return }
            working = "Writing a message…"
            defer { working = nil }
            if let result = try? await backend.action("commit_message", session: sessionID, timeout: 95) {
                let text = result["code_git_message"]?["text"]?.stringValue ?? ""
                let note = result["code_git_message"]?["note"]?.stringValue ?? ""
                if !text.isEmpty { message = text } else if !note.isEmpty { said = note }
            }
        }
    }

    private func draftPull() {
        Task {
            guard let backend = store.backend else { return }
            working = "Drafting the pull request…"
            defer { working = nil }
            do {
                let result = try await backend.action("pr_draft", session: sessionID, timeout: 155)
                if let found = result["code_pr_draft"]?["draft"], found["title"] != nil {
                    draft = PullDraft(title: found["title"]?.stringValue ?? "", body: found["body"]?.stringValue ?? "",
                                      base: found["base"]?.stringValue ?? "main")
                } else {
                    let note = result["code_pr_draft"]?["note"]?.stringValue ?? result.said
                    said = note.isEmpty ? "Couldn’t draft a pull request." : note
                }
            } catch {
                said = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
            }
        }
    }
}

/// The pull request as drafted, to change before it's opened.
private struct PullDraftForm: View {
    let draft: GitPane.PullDraft
    let onOpen: (String, String, String) -> Void
    let onCancel: () -> Void
    @State private var title = ""
    @State private var text = ""
    @State private var base = ""

    var body: some View {
        Form {
            Section("Title") { TextField("Title", text: $title) }
            Section("Into") { TextField("Base branch", text: $base).textInputAutocapitalization(.never) }
            Section("Description") { TextField("Description", text: $text, axis: .vertical).lineLimit(6...20) }
        }
        .navigationTitle("Pull Request")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) }
            ToolbarItem(placement: .confirmationAction) {
                Button("Open") { onOpen(title, text, base) }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { title = draft.title; text = draft.body; base = draft.base }
    }
}

// MARK: - Commands

/// The session's slash commands (the project's and yours, and Eden Code's own: /compact,
/// /clear…), sent as the Mac's command palette sends them, and the effort the session thinks
/// at.
struct CommandsPane: View {
    let sessionID: Int
    @Environment(EdenCodeStore.self) private var store
    @State private var custom: [JSONValue] = []
    @State private var said: String?
    @State private var working = false
    @State private var typed = ""

    static let builtIn: [(name: String, help: String)] = [
        ("compact", "Summarize the conversation so far to free up context"),
        ("clear", "Start the conversation over"),
        ("context", "How full the context window is"),
        ("cost", "What this session has cost"),
        ("review", "Review the changes on this branch"),
    ]
    static let efforts = ["low", "medium", "high", "xhigh", "max"]

    var body: some View {
        List {
            if let said {
                Text(said).font(.footnote).foregroundStyle(EdenTheme.muted)
            }
            Section("Run a command") {
                HStack {
                    Text("/").font(.system(.body, design: .monospaced)).foregroundStyle(EdenTheme.muted)
                    TextField("compact keep the file names", text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { send(typed) }
                    Button("Run") { send(typed) }.disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty || working)
                }
            }
            Section("Eden Code") {
                ForEach(Self.builtIn, id: \.name) { item in row(item.name, item.help) }
            }
            if !custom.isEmpty {
                Section("This project and yours") {
                    ForEach(Array(custom.enumerated()), id: \.offset) { _, item in
                        row(item["name"]?.stringValue ?? "", item["help"]?.stringValue ?? "")
                    }
                }
            }
            Section("Effort") {
                Picker("Thinks at", selection: Binding(get: { "" }, set: { effort($0) })) {
                    Text("Choose…").tag("")
                    ForEach(Self.efforts, id: \.self) { Text($0 == "xhigh" ? "Extra high" : $0.capitalized).tag($0) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .task {
            if let result = try? await store.backend?.action("commands", session: sessionID, timeout: 20) {
                let own = Set(Self.builtIn.map(\.name))
                custom = (result["slash_list"]?["items"]?.arrayValue ?? []).filter { !own.contains($0["name"]?.stringValue ?? "") }
            }
        }
    }

    private func row(_ name: String, _ help: String) -> some View {
        Button { send(name) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("/\(name)").font(.system(.body, design: .monospaced)).foregroundStyle(EdenTheme.ink)
                if !help.isEmpty { Text(help).font(.footnote).foregroundStyle(EdenTheme.muted) }
            }
        }
        .disabled(working)
    }

    private func send(_ command: String) {
        let text = command.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let backend = store.backend else { return }
        Task {
            working = true
            defer { working = false }
            do {
                let result = try await backend.action("command", session: sessionID, ["text": .string("/" + (text.hasPrefix("/") ? String(text.dropFirst()) : text))], timeout: 20)
                said = result.said.isEmpty ? "Sent /\(text.hasPrefix("/") ? String(text.dropFirst()) : text)." : result.said
                typed = ""
            } catch {
                said = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
            }
        }
    }

    private func effort(_ value: String) {
        guard !value.isEmpty, let backend = store.backend else { return }
        Task {
            do {
                let result = try await backend.action("effort", session: sessionID, ["effort": .string(value)], timeout: 15)
                said = result.said.isEmpty ? "It thinks at \(value == "xhigh" ? "extra high" : value) from its next step." : result.said
            } catch {
                said = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
            }
        }
    }
}
