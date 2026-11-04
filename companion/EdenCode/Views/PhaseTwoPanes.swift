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
struct TerminalPane: View {
    let sessionID: Int
    @Environment(EdenCodeStore.self) private var store
    @State private var term: String?
    @State private var screen = TerminalText()
    @State private var next = 0
    @State private var line = ""
    @State private var problem: String?
    @State private var exited = false
    @State private var reading: Task<Void, Never>?
    @FocusState private var typing: Bool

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
        .onDisappear { reading?.cancel() }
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
            .buttonStyle(.borderedProminent)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var console: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    Text(screen.text.isEmpty ? " " : screen.text)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(Color(white: 0.92))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(12)
                    Color.clear.frame(height: 1).id("end")
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: screen.text) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            }
            .background(Color(white: 0.08))
            .onTapGesture { typing = true }
            if exited {
                Text("The shell ended.").font(.footnote).foregroundStyle(EdenTheme.muted).padding(6)
            }
            keys
            HStack(spacing: 8) {
                Text("$").font(.system(.body, design: .monospaced)).foregroundStyle(EdenTheme.muted)
                TextField("Type a command", text: $line)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .onSubmit { send(line + "\r"); line = ""; typing = true }
                    .submitLabel(.send)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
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
                Button("Clear") { screen = TerminalText() }.buttonStyle(.bordered).font(.footnote)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
        }
    }

    private func key(_ label: String, _ bytes: String) -> some View {
        Button(label) { send(line + bytes); line = "" }
            .buttonStyle(.bordered)
            .font(.system(.footnote, design: .monospaced))
            .accessibilityLabel(label == "⌃C" ? "Control C" : label)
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
            try? await backend.termResize(term: opened.term, cols: 100, rows: 32)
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

/// A shell's output as plain text: colour, cursor and title codes taken out; a carriage return
/// starts its line over; a backspace takes one character back. At most `limit` characters kept.
struct TerminalText: Equatable {
    private(set) var text = ""
    var limit = 200_000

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
        if out.count > limit { out = String(out.suffix(limit)) }
        text = out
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
                    .background(EdenTheme.accent.opacity(0.13), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(artifact.title.isEmpty ? "Artifact" : artifact.title)
                        .font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.ink).lineLimit(1)
                    Text("\(kindName) · version \(artifact.version)").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                }
                Spacer(minLength: 6)
                Text("Open").font(.eden(size: 12, weight: .semibold)).foregroundStyle(EdenTheme.accent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(EdenTheme.accent.opacity(0.1), in: .capsule)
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
