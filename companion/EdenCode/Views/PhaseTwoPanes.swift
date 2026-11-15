import SwiftUI
import UIKit
import WebKit

// MARK: - Terminal

/// The session's terminal: the Mac's own shell in the session's project (the same one its
/// window's Terminal pane runs), read and typed into from the iPad. Unlocked with Face ID or
/// Touch ID once per session (the owner's choice, 2026-11-04), not before every command; the
/// unlock lasts until the app quits. The Mac lets only the device that opened it read or type.
///
/// What it draws: the shell's text, its colour and cursor codes taken out, its carriage
/// returns honoured line by line. A full-screen program (vim, top) won't draw right here: use
/// the Mac for those.
///
/// The iPhone (2026-11-15, the owner's ask): the same terminal, full screen over the session
/// (its title's menu › Terminal), with `dismiss`: Done hides it and leaves the shell running on
/// the Mac (opening it again carries on), smaller text, and the shell sized to the phone's
/// width so its lines wrap where the screen ends rather than run off to the side.
struct TerminalPane: View {
    let sessionID: Int
    /// Set on the iPhone, where the terminal is a full-screen cover: Done (and closing it) hide it.
    var dismiss: (() -> Void)? = nil
    @Environment(EdenCodeStore.self) private var store
    @State private var term: String?
    @State private var screen = TerminalText()
    @State private var next = 0
    @State private var line = ""
    @State private var problem: String?
    @State private var exited = false
    @State private var reading: Task<Void, Never>?
    /// The columns and rows last sent to the Mac (the iPhone's, from the screen's size).
    @State private var sentGrid: [Int] = []
    @State private var resizing: Task<Void, Never>?
    @FocusState private var typing: Bool

    private var phone: Bool { dismiss != nil }
    private var size: CGFloat { phone ? Term.phoneSize : Term.size }

    var body: some View {
        Group {
            if !store.terminalUnlocked.contains(sessionID) {
                locked
            } else if let problem {
                ContentUnavailableView("No Terminal", systemImage: "terminal", description: Text(problem))
            } else {
                console
            }
        }
        .overlay(alignment: .topLeading) {
            if phone && (!store.terminalUnlocked.contains(sessionID) || problem != nil) {
                doneButton(dark: false).padding(.horizontal, 18).padding(.top, 10)
            }
        }
        .onDisappear { reading?.cancel(); resizing?.cancel() }
    }

    /// The iPhone's way back to the session (on the console's dark bar, or over the lock).
    private func doneButton(dark: Bool) -> some View {
        Button { reading?.cancel(); dismiss?() } label: {
            Text("Done").font(.system(size: 15, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Color.white.opacity(dark ? 0.12 : 0), in: .capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(dark ? Term.ink : EdenTheme.accentFill)
        .accessibilityHint("Hides the terminal. It keeps running on your Mac.")
    }

    private var locked: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield").font(.system(size: 38)).foregroundStyle(EdenTheme.muted)
            Text("The terminal runs commands on your Mac.").font(.eden(size: 16, weight: .semibold)).foregroundStyle(EdenTheme.ink)
            Text("Unlock it once for this session.").font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
            Button {
                Task {
                    if await OwnerCheck.confirm("Open your Mac’s terminal for this session") {
                        store.terminalUnlocked.insert(sessionID)
                        await start()
                    }
                }
            } label: {
                Label("Unlock with Face ID", systemImage: "faceid").padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent).tint(EdenTheme.accentFill)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The Mac window's terminal look (the owner's screenshot, 2026-11-04): deep navy, a tab
    /// chip for the shell, "Send to Eden Code" on the right, and typing right at the prompt.
    private var console: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if phone { doneButton(dark: true) }
                HStack(spacing: 10) {
                    Text("zsh 1").font(.system(size: 15, design: .monospaced))
                    Button { close() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                        .accessibilityLabel("Close the terminal")
                }
                .foregroundStyle(Term.ink)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Color.white.opacity(0.12), in: .capsule)
                Spacer()
                Button(phone ? "Send to session" : "Send to Eden Code") { sendToSession() }
                    .font(.system(size: 14))
                    .foregroundStyle(screen.text.isEmpty ? Term.dim : Term.ink)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color.white.opacity(0.06), in: .capsule)
                    .disabled(screen.text.isEmpty)
                    .accessibilityHint("Sends the terminal’s last lines to the session as a message")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, phone ? 12 : 18).padding(.top, 14).padding(.bottom, 8)

            GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: 0) {
                        // In blocks of lines, made only near the screen: new output lays out the
                        // last block again, not up to 200,000 characters as one text.
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(screen.blocks) { block in
                                TerminalBlock(text: block.text, size: size).equatable()
                            }
                        }
                        // The prompt's line, and what's typed right after it, as in a terminal.
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(screen.current).font(Term.font(size)).foregroundStyle(Term.ink).fixedSize()
                            TextField("", text: $line)
                                .font(Term.font(size))
                                .foregroundStyle(Term.ink)
                                .tint(Term.ink)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($typing)
                                .onSubmit { send(line + "\r"); line = ""; typing = true }
                                .frame(minWidth: phone ? 120 : 200)
                                .accessibilityLabel("Type a command")
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, phone ? 12 : 22).padding(.vertical, 10)
                    // (At least the screen's width: narrower, a two-way scroll view centred the
                    // lines, 2026-11-15's iPhone screenshot.)
                    .frame(minWidth: geo.size.width, alignment: .topLeading)
                }
                .defaultScrollAnchor(.topLeading, for: .alignment)  // (a short screen starts at the top left, as the Mac's)
                .defaultScrollAnchor(.bottom, for: .sizeChanges)  // (new output keeps the prompt in view)
                .onChange(of: screen.text) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: geo.size, initial: true) { _, space in fit(space) }
            .onChange(of: term) { _, _ in fit(geo.size) }
            }
            .contentShape(.rect)
            .onTapGesture { typing = true }
            if exited {
                Text("The shell ended.").font(.system(size: 13)).foregroundStyle(Term.dim).padding(.horizontal, 22).padding(.bottom, 6)
            }
            keys
        }
        .background(Term.back)
        .clipShape(.rect(cornerRadius: phone ? 0 : 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: phone ? 0 : 22, style: .continuous).strokeBorder(Color.white.opacity(phone ? 0 : 0.08)))
        .padding(phone ? 0 : 10)
        .background { if phone { Term.back.ignoresSafeArea() } }  // (full screen: under the clock too)
        .environment(\.colorScheme, .dark)
        .task { if term == nil { await start() } }
    }

    /// The keys a touch keyboard hasn't got: Ctrl-C, Tab, Esc, the arrows, Ctrl-D, clear.
    private var keys: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                key("⌃C", "\u{3}")
                key("Tab", "\t")
                key("Esc", "\u{1B}")
                key("↑", "\u{1B}[A")
                key("↓", "\u{1B}[B")
                key("←", "\u{1B}[D")
                key("→", "\u{1B}[C")
                key("⌃D", "\u{4}")
                key("⌃L", "\u{C}")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color.white.opacity(0.03))
    }

    private func key(_ label: String, _ bytes: String) -> some View {
        Button { send(line + bytes); line = "" } label: {
            Text(label)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(Term.ink)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.white.opacity(0.08), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label == "⌃C" ? "Control C" : label)
    }

    /// The terminal's last lines, to the session as a message (the Mac's "Send to Eden Code").
    private func sendToSession() {
        let lines = screen.text.split(separator: "\n", omittingEmptySubsequences: false).suffix(60).joined(separator: "\n")
        guard !lines.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let backend = store.backend else { return }
        Task { _ = try? await backend.send(id: sessionID, text: "From the terminal:\n```\n\(lines)\n```") }
        // (The iPhone's terminal covers the session: back to it, to see the message go in.)
        if phone { reading?.cancel(); dismiss?() }
    }

    private func close() {
        reading?.cancel()
        if let term, let backend = store.backend { Task { try? await backend.termClose(term: term) } }
        term = nil
        screen = TerminalText()
        if let dismiss { dismiss() } else { store.pane = nil }
    }

    /// The iPhone's shell sized to its screen (what's left inside the console's padding), once
    /// the size settles (rotating sends one, not one per frame). The iPad keeps 100 × 32.
    private func fit(_ space: CGSize) {
        guard phone, let term, let backend = store.backend, space.width > 0, space.height > 0 else { return }
        let grid = Term.grid(CGSize(width: space.width - 24, height: space.height - 20), size: size)
        guard sentGrid != [grid.cols, grid.rows] else { return }
        resizing?.cancel()
        resizing = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            sentGrid = [grid.cols, grid.rows]
            try? await backend.termResize(term: term, cols: grid.cols, rows: grid.rows)
        }
    }

    private func start() async {
        guard let backend = store.backend else { return }
        do {
            let opened = try await backend.termOpen(id: sessionID)
            term = opened.term
            next = opened.next
            problem = nil
            reading?.cancel()
            reading = Task { await read(backend, term: opened.term) }
            sentGrid = []
            if !phone { try? await backend.termResize(term: opened.term, cols: 100, rows: 32) }  // (the iPhone's: fit)
        } catch {
            problem = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
        }
    }

    private func read(_ backend: any CodeBackend, term: String) async {
        var failures = 0
        while !Task.isCancelled {
            do {
                let chunk = try await backend.termRead(term: term, after: next, wait: 20)
                failures = 0
                next = chunk.next
                if chunk.dropped { screen.add("\n[…earlier output dropped…]\n") }
                let bytes = chunk.bytes
                if !bytes.isEmpty { screen.add(String(decoding: bytes, as: UTF8.self)) }
                if chunk.exited { exited = true; return }
            } catch {
                failures += 1
                if failures > 5 { problem = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription; return }
                try? await Task.sleep(for: .seconds(Double(failures)))
            }
        }
    }

    private func send(_ text: String) {
        guard let term, let backend = store.backend, !text.isEmpty else { return }
        Task { try? await backend.termWrite(term: term, data: text) }
    }
}

/// Some of the terminal's lines, as one text (TerminalText.blocks).
struct TerminalBlock: View, Equatable {
    let text: String
    var size: CGFloat = Term.size

    var body: some View {
        Text(text)
            .font(Term.font(size))
            .foregroundStyle(Term.ink)
            .textSelection(.enabled)
            .fixedSize(horizontal: true, vertical: false)
    }
}

/// A shell's output as plain text: colour, cursor and title codes taken out; a carriage return
/// starts its line over; a backspace takes one character back. At most `limit` characters kept.
struct TerminalText: Equatable {
    private(set) var text = ""
    var limit = 200_000
    /// Lines that went off the front (past limit): the blocks keep their numbers as they go.
    private(set) var droppedLines = 0
    /// Everything before the prompt's line, `blockLines` lines a block, numbered from the
    /// shell's first line: new output changes only the last block (and the first, as old
    /// lines go), so only those are laid out again. A blank line is a space, so every line
    /// keeps its height wherever the blocks are cut.
    private(set) var blocks: [Block] = []
    static let blockLines = 64

    struct Block: Identifiable, Equatable {
        var id: Int
        var text: String
    }

    /// Everything before the last line (with its newline), and the last line: the prompt the
    /// next command is typed after.
    var earlier: String {
        guard let cut = text.lastIndex(of: "\n") else { return "" }
        return String(text[..<cut])
    }
    var current: String {
        guard let cut = text.lastIndex(of: "\n") else { return text }
        return String(text[text.index(after: cut)...])
    }

    mutating func add(_ chunk: String) {
        var out = text
        var lineStart = out.lastIndex(of: "\n").map { out.index(after: $0) } ?? out.startIndex
        var pendingReturn = false
        for char in Self.plain(chunk) {
            switch char {
            case "\r\n", "\n":
                pendingReturn = false
                out.append("\n")
                lineStart = out.endIndex
            case "\r":
                pendingReturn = true
            case "\u{8}":
                if out.endIndex > lineStart { out.removeLast() }
            default:
                if pendingReturn {
                    out.removeSubrange(lineStart..<out.endIndex)
                    pendingReturn = false
                }
                out.append(char)
            }
        }
        // (Bytes first: counting characters walks the whole text, and fewer bytes than the
        // limit is always fewer characters.)
        if out.utf8.count > limit, out.count > limit {
            droppedLines += out.prefix(out.count - limit).utf8.reduce(0) { $1 == 10 ? $0 + 1 : $0 }
            out = String(out.suffix(limit))
        }
        text = out
        blocks = Self.blocks(of: out, firstLine: droppedLines)
    }

    static func blocks(of text: String, firstLine: Int) -> [Block] {
        var lines = text.utf8.split(separator: 10, omittingEmptySubsequences: false)
        lines.removeLast()  // (the prompt's line: drawn with the typing after it)
        var out: [Block] = []
        var at = 0
        while at < lines.count {
            let line = firstLine + at
            let end = min(lines.count, at + blockLines - line % blockLines)
            let text = lines[at..<end].map { $0.isEmpty ? " " : String(Substring($0)) }.joined(separator: "\n")
            out.append(Block(id: line / blockLines, text: text))
            at = end
        }
        return out
    }

    /// ESC [ … letter (CSI), ESC ] … BEL or ESC \ (OSC: titles), and other ESC x pairs, gone;
    /// other control characters (bell) too, but tab, newline, return and backspace kept.
    static func plain(_ s: String) -> String {
        var out = ""
        var it = s.makeIterator()
        while let c = it.next() {
            if c == "\u{1B}" {
                guard let kind = it.next() else { break }
                if kind == "[" {
                    while let n = it.next() { if let a = n.asciiValue, (0x40...0x7E).contains(a) { break } }
                } else if kind == "]" {
                    var last: Character = " "
                    while let n = it.next() { if n == "\u{7}" || (last == "\u{1B}" && n == "\\") { break }; last = n }
                }
                continue
            }
            // ("\r\n" is one Character in Swift, and its asciiValue is a newline's: first.)
            if c == "\r\n" { out.append("\n"); continue }
            if let a = c.asciiValue, a < 0x20, !["\n", "\r", "\t", "\u{8}"].contains(c) { continue }
            out.append(c)
        }
        return out
    }
}

/// The terminal's colours, as the Mac window's.
enum Term {
    static let back = LinearGradient(colors: [Color(UIColor(hex: 0x161C27, alpha: 1)), Color(UIColor(hex: 0x10151F, alpha: 1))],
                                     startPoint: .top, endPoint: .bottom)
    static let ink = Color(white: 0.9)
    static let dim = Color(white: 0.55)
    static let size: CGFloat = 15
    /// The iPhone's: about 45 columns across a portrait iPhone instead of 36.
    static let phoneSize: CGFloat = 12
    static let font = font(size)
    static func font(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }

    /// The shell's columns and rows that fill `space` at `size` (each at least the Mac's own
    /// minimum: 20 columns, 5 rows), so its lines wrap where the screen ends.
    static func grid(_ space: CGSize, size: CGFloat) -> (cols: Int, rows: Int) {
        let mono = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let cell = ("M" as NSString).size(withAttributes: [.font: mono])
        let cols = Int((space.width / max(cell.width, 1)).rounded(.down))
        let rows = Int((space.height / max(mono.lineHeight, 1)).rounded(.down))
        return (max(20, min(cols, 500)), max(5, min(rows, 300)))
    }
}

// MARK: - Artifacts

/// An artifact's card in the transcript, as on the Mac: its kind's mark, its title, its version.
struct ArtifactCard: View {
    let artifact: PhoneEntry.Artifact
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Text(artifact.kind == "svg" ? "◇" : artifact.kind == "markdown" ? "¶" : "</>")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(EdenTheme.accent)
                    .frame(width: 40, height: 40)
                    .background(EdenTheme.accentFill.opacity(0.13), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(artifact.title.isEmpty ? "Artifact" : artifact.title)
                        .font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                    Text("\(kindName) · version \(artifact.version)").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                }
                Spacer(minLength: 6)
                Text("Open").font(.eden(size: 12, weight: .semibold)).foregroundStyle(EdenTheme.accent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(EdenTheme.accentFill.opacity(0.1), in: .capsule)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .edenCard(radius: 14)
        }
        .buttonStyle(PressScale(scale: 0.98))
        .accessibilityLabel("Artifact: \(artifact.title), version \(artifact.version). Open")
    }

    private var kindName: String {
        switch artifact.kind {
        case "svg": "SVG"
        case "markdown": "Markdown"
        default: "HTML"
        }
    }
}

/// One artifact, as the Mac's Artifact pane: Preview (the page itself, in a web view of its
/// own with no access to anything else), Code, the version arrows, Copy.
struct ArtifactPane: View {
    let shown: EdenCodeStore.ShownArtifact
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var version = 0
    @State private var versions = 1
    @State private var title = ""
    @State private var kind = "html"
    @State private var content: String?
    @State private var code = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title.isEmpty ? "Artifact" : title).font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                    Text(kind.uppercased()).font(.eden(size: 11)).foregroundStyle(EdenTheme.muted)
                }
                Spacer()
                Picker("View", selection: $code) {
                    Text("Preview").tag(false)
                    Text("Code").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
                Button { Task { await load(version - 1) } } label: { Image(systemName: "chevron.left") }
                    .disabled(version <= 1)
                Text("\(version) / \(versions)").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted).monospacedDigit()
                Button { Task { await load(version + 1) } } label: { Image(systemName: "chevron.right") }
                    .disabled(version >= versions)
                if let content {
                    Button { UIPasteboard.general.string = content } label: { Image(systemName: "doc.on.doc") }
                        .accessibilityLabel("Copy")
                }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            Group {
                if let problem {
                    ContentUnavailableView("Can’t Show It", systemImage: "exclamationmark.triangle", description: Text(problem))
                } else if let content {
                    if code {
                        ScrollView([.vertical, .horizontal]) {
                            Text(content).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).padding(12)
                        }
                        .background(EdenTheme.fill.opacity(0.5), in: .rect(cornerRadius: 12))
                    } else if kind == "markdown" {
                        ScrollView {
                            Text((try? AttributedString(markdown: content, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(content))
                                .font(.eden(size: 15)).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        }
                    } else {
                        ArtifactWebView(html: kind == "svg" ? Self.svgPage(content) : content)
                            .clipShape(.rect(cornerRadius: 12))
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .task { await load(shown.version) }
    }

    private func load(_ wanted: Int) async {
        guard let backend = store.backend else { return }
        do {
            let result = try await backend.action("artifact", session: shown.session,
                                                  ["aid": .string(shown.aid), "version": .int(wanted)], timeout: 20)
            guard let found = result["artifact_content"] else { problem = result.said.isEmpty ? "The Mac didn’t send it." : result.said; return }
            if let error = found["error"]?.stringValue, !error.isEmpty { problem = error; return }
            version = found["version"]?.intValue ?? wanted
            versions = found["versions"]?.intValue ?? max(version, 1)
            title = found["title"]?.stringValue ?? ""
            kind = found["format"]?.stringValue ?? "html"
            content = found["content"]?.stringValue ?? ""
            problem = nil
        } catch {
            problem = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
        }
    }

    static func svgPage(_ svg: String) -> String {
        "<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
            + "<style>html,body{margin:0;height:100%;background:#fff}body{display:grid;place-items:center}svg{max-width:100%;height:auto}</style>"
            + "</head><body>\(svg)</body></html>"
    }
}

/// The artifact's page in a web view of its own: no cookies or storage kept, no address to
/// reach this app's data, links open in Safari.
struct ArtifactWebView: UIViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.loadHTMLString(html, baseURL: nil)
        context.coordinator.loaded = html
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        if context.coordinator.loaded != html {
            context.coordinator.loaded = html
            view.loadHTMLString(html, baseURL: nil)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var loaded = ""

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            if action.navigationType == .linkActivated, let url = action.request.url, ["http", "https"].contains(url.scheme ?? "") {
                await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}
