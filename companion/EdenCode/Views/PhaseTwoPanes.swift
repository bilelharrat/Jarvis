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
    @Environment(\.scenePhase) private var phase
    /// The shell: opened once, read, typed into in order (TerminalSession).
    @State private var shell: TerminalSession
    @State private var line = ""
    /// Face ID said no (or was cancelled): said under the button.
    @State private var unlockFailed = false
    /// What this device can check the owner with: with no passcode the terminal stays locked
    /// and says why (R2-62). Read again on coming back, as a passcode may have been set.
    @State private var deviceLock = OwnerCheck.Lock.ask
    /// The ✕ asks first: it ends the shell and whatever runs in it.
    @State private var confirmingClose = false
    /// The console is scrolled to its end: new output keeps it there; scrolled up, it stays put.
    @State private var atEnd = true
    @FocusState private var typing: Bool
    /// The terminal's text grows with Dynamic Type (from the iPad's 15 pt and the iPhone's 12).
    @ScaledMetric(relativeTo: .body) private var padSize: CGFloat = Term.size
    @ScaledMetric(relativeTo: .body) private var phoneSize: CGFloat = Term.phoneSize

    init(sessionID: Int, dismiss: (() -> Void)? = nil) {
        self.sessionID = sessionID
        self.dismiss = dismiss
        _shell = State(initialValue: TerminalSession(sessionID: sessionID, phone: dismiss != nil))
    }

    private var phone: Bool { dismiss != nil }
    private var size: CGFloat { Term.capped(phone ? phoneSize : padSize, base: phone ? Term.phoneSize : Term.size) }

    var body: some View {
        Group {
            if !store.terminalUnlocked.contains(sessionID) {
                locked
            } else if let problem = shell.problem {
                ContentUnavailableView {
                    Label("No Terminal", systemImage: "terminal")
                } description: {
                    Text(problem)
                } actions: {
                    Button("Try Again") { Task { await shell.restart() } }
                        .buttonStyle(.borderedProminent).tint(EdenTheme.accentFill)
                }
            } else {
                console
            }
        }
        .overlay(alignment: .topLeading) {
            if phone && (!store.terminalUnlocked.contains(sessionID) || shell.problem != nil) {
                doneButton(dark: false).padding(.horizontal, 18).padding(.top, 10)
            }
        }
        // (Out of the app switcher's picture: what the shell printed may be secret.)
        .overlay {
            if phase != .active && store.terminalUnlocked.contains(sessionID) {
                ZStack {
                    Term.back
                    Image(systemName: "lock.fill").font(.system(size: 30)).foregroundStyle(Term.dim)
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
        }
        .onAppear {
            shell.backend = store.backend
            deviceLock = Self.currentLock()
        }
        .onChange(of: phase) { _, now in if now == .active { deviceLock = Self.currentLock() } }
        .onDisappear { shell.stopReading() }
    }

    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    private static func currentLock() -> OwnerCheck.Lock {
        #if DEBUG
        if let forced = EdenDebug.deviceLock { return forced }
        #endif
        return OwnerCheck.lock()
    }

    /// The locked terminal's words on a device that can't check the owner: nil when Face ID or
    /// the passcode can (the unlock button shows instead).
    nonisolated static func lockedWords(_ lock: OwnerCheck.Lock, device: String) -> String? {
        guard lock == .noPasscode else { return nil }
        return "This \(device) has no passcode, so nothing can check it’s you. Set one in Settings › Face ID & Passcode to unlock the terminal."
    }

    /// The iPhone's way back to the session (on the console's dark bar, or over the lock).
    private func doneButton(dark: Bool) -> some View {
        Button { shell.stopReading(); dismiss?() } label: {
            // (One word on one line: at AX5 it broke into "Don / e".)
            Text("Done").font(.eden(size: 15, weight: .semibold))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 14).padding(.vertical, 7)
                .frame(minHeight: 44)
                .background(Color.white.opacity(dark ? 0.12 : 0), in: .capsule)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(dark ? Term.ink : EdenTheme.accentFill)
        .accessibilityHint("Hides the terminal. It keeps running on your Mac.")
    }

    private var locked: some View {
        let kind = OwnerCheck.biometry()
        return VStack(spacing: 14) {
            Image(systemName: "lock.shield").font(.system(size: 38)).foregroundStyle(EdenTheme.muted)
            Text("The terminal runs commands on your Mac.").font(.eden(size: 16, weight: .semibold)).foregroundStyle(EdenTheme.ink)
            if let words = Self.lockedWords(deviceLock, device: device) {
                // (Fails closed: no passcode, nothing to unlock with, so no button.)
                Image(systemName: "lock.trianglebadge.exclamationmark").font(.system(size: 20))
                    .foregroundStyle(EdenTheme.failInk).accessibilityHidden(true)
                Text(words)
                    .font(.eden(size: 14)).foregroundStyle(EdenTheme.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("terminal-no-passcode")
            } else {
                Text("Unlock it once for this session.").font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                Button {
                    Task {
                        unlockFailed = false
                        if await OwnerCheck.confirm("Open your Mac’s terminal for this session") {
                            // (The console opens the shell as it appears: once.)
                            shell.backend = store.backend
                            store.terminalUnlocked.insert(sessionID)
                        } else {
                            deviceLock = Self.currentLock()  // (a passcode taken off meanwhile says so)
                            unlockFailed = deviceLock != .noPasscode
                        }
                    }
                } label: {
                    Label(Self.unlockTitle(kind), systemImage: Self.unlockSymbol(kind)).padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent).tint(EdenTheme.accentFill)
            }
            if unlockFailed {
                Text("Not unlocked. Try again.").font(.eden(size: 14)).foregroundStyle(EdenTheme.failInk)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: unlockFailed) { _, failed in
            if failed { UIAccessibility.post(notification: .announcement, argument: "Not unlocked. Try again.") }
        }
    }

    /// The unlock button's words and symbol for the phone's own check.
    nonisolated static func unlockTitle(_ kind: OwnerCheck.Biometry) -> String {
        switch kind {
        case .faceID: "Unlock with Face ID"
        case .touchID: "Unlock with Touch ID"
        case .opticID: "Unlock with Optic ID"
        case .passcode: "Unlock with Passcode"
        }
    }

    nonisolated static func unlockSymbol(_ kind: OwnerCheck.Biometry) -> String {
        switch kind {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        case .passcode: "lock"
        }
    }

    /// The Mac window's terminal look (the owner's screenshot, 2026-11-04): deep navy, a tab
    /// chip for the shell, "Send to Eden Code" on the right, and typing right at the prompt.
    private var console: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if phone { doneButton(dark: true) }
                HStack(spacing: 4) {
                    Text("zsh 1").font(.system(size: 15, design: .monospaced)).lineLimit(1).fixedSize()
                    Button { confirmingClose = true } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Close the terminal")
                    .accessibilityHint("Ends the shell on your Mac")
                }
                .foregroundStyle(Term.ink)
                .padding(.leading, 14).padding(.trailing, 2)
                .background(Color.white.opacity(0.12), in: .capsule)
                Spacer()
                Button(phone ? "Send to session" : "Send to Eden Code") { sendToSession() }
                    .font(.system(size: 14))
                    .foregroundStyle(shell.screen.text.isEmpty || shell.sending ? Term.dim : Term.ink)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color.white.opacity(0.06), in: .capsule)
                    .disabled(shell.screen.text.isEmpty || shell.sending)
                    .accessibilityHint("Sends the terminal’s last lines to the session as a message")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, phone ? 12 : 18).padding(.top, 14).padding(.bottom, 8)
            .confirmationDialog("End the shell?", isPresented: $confirmingClose, titleVisibility: .visible) {
                Button("End the Shell", role: .destructive) { close() }
            } message: {
                Text("It ends the shell on your Mac, and anything running in it. Done hides the terminal and keeps it running.")
            }

            GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: 0) {
                        // In blocks of lines, made only near the screen: new output lays out the
                        // last block again, not up to 200,000 characters as one text.
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(shell.screen.blocks) { block in
                                TerminalBlock(text: block.text, size: size).equatable()
                            }
                        }
                        // The prompt's line, and what's typed right after it, as in a terminal.
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(shell.screen.current).font(Term.font(size)).foregroundStyle(Term.ink).fixedSize()
                            TextField(shell.term == nil && !shell.exited ? "Opening the shell…" : "", text: $line)
                                .font(Term.font(size))
                                .foregroundStyle(Term.ink)
                                .tint(Term.ink)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .focused($typing)
                                .disabled(shell.exited)
                                .onSubmit {
                                    // (Kept in the line until the shell can take it.)
                                    if shell.send(line + "\r") { line = "" }
                                    typing = true
                                }
                                .onKeyPress(phases: .down) { press in
                                    guard let bytes = TerminalSession.bytes(for: press.key, characters: press.characters, modifiers: press.modifiers) else { return .ignored }
                                    return key(bytes) ? .handled : .ignored
                                }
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
                .onScrollGeometryChange(for: Bool.self) { scroll in
                    Term.atEnd(offset: scroll.contentOffset.y, visible: scroll.containerSize.height, content: scroll.contentSize.height)
                } action: { _, end in
                    atEnd = end
                }
                // (New output keeps the prompt in view, unless the owner scrolled up to read.)
                .onChange(of: shell.screen.text) { _, _ in if atEnd { proxy.scrollTo("end", anchor: .bottom) } }
            }
            .onChange(of: geo.size, initial: true) { _, space in shell.fit(space, size: size) }
            .onChange(of: shell.term) { _, _ in shell.fit(geo.size, size: size) }
            .onChange(of: size) { _, _ in shell.fit(geo.size, size: size) }
            }
            .contentShape(.rect)
            .onTapGesture { typing = true }
            if shell.exited {
                HStack(spacing: 12) {
                    Text("The shell ended.").font(.system(size: 13)).foregroundStyle(Term.dim)
                    Button("Start a New Shell") { Task { await shell.restart() } }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Term.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Color.white.opacity(0.12), in: .capsule)
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 22).padding(.bottom, 6)
            }
            if let why = shell.sendProblem {
                Text(why).font(.system(size: 13)).foregroundStyle(Color(white: 0.85)).padding(.horizontal, 22).padding(.bottom, 6)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            keys
        }
        .background(Term.back)
        .clipShape(.rect(cornerRadius: phone ? 0 : 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: phone ? 0 : 22, style: .continuous).strokeBorder(Color.white.opacity(phone ? 0 : 0.08)))
        .padding(phone ? 0 : 10)
        .background { if phone { Term.back.ignoresSafeArea() } }  // (full screen: under the clock too)
        .environment(\.colorScheme, .dark)
        .task {
            shell.backend = store.backend
            await shell.start()
        }
    }

    /// The keys a touch keyboard hasn't got: Ctrl-C, Tab, Esc, the arrows, Ctrl-D, clear.
    static let touchKeys: [(label: String, spoken: String, bytes: String)] = [
        ("⌃C", "Control C", "\u{3}"),
        ("Tab", "Tab", "\t"),
        ("Esc", "Escape", "\u{1B}"),
        ("↑", "Up arrow", "\u{1B}[A"),
        ("↓", "Down arrow", "\u{1B}[B"),
        ("←", "Left arrow", "\u{1B}[D"),
        ("→", "Right arrow", "\u{1B}[C"),
        ("⌃D", "Control D", "\u{4}"),
        ("⌃L", "Control L, clear", "\u{C}"),
    ]

    private var keys: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Self.touchKeys, id: \.label) { key in
                    chip(key.label, key.spoken, key.bytes)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
        .background(Color.white.opacity(0.03))
        .disabled(!shell.ready)
    }

    private func chip(_ label: String, _ spoken: String, _ bytes: String) -> some View {
        Button { _ = key(bytes) } label: {
            Text(label)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(shell.ready ? Term.ink : Term.dim)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.white.opacity(0.08), in: .capsule)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
    }

    /// A key's bytes, after what's typed in the line (as a terminal would have had it already).
    private func key(_ bytes: String) -> Bool {
        guard shell.send(line + bytes) else { return false }
        line = ""
        return true
    }

    /// The terminal's last lines, to the session as a message: the iPhone's terminal (over the
    /// session) goes once they went, to see the message go in; if they didn't, it stays and says why.
    private func sendToSession() {
        Task {
            guard await shell.sendToSession() else { return }
            if phone { shell.stopReading(); dismiss?() }
        }
    }

    private func close() {
        shell.close()
        line = ""
        if let dismiss { dismiss() } else { store.pane = nil }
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
/// What a chunk ends inside (a character's bytes, an escape sequence, a carriage return) carries
/// into the next: the Mac cuts its reads wherever they fall.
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

    /// A carriage return that ended the last chunk: the next character starts its line over.
    private var pendingReturn = false
    /// An escape sequence the last chunk ended inside, finished by the next.
    private var pendingEscape = ""
    /// The first bytes of a character the last chunk cut in two.
    private var pendingBytes = Data()
    /// The last block's first line, and where it starts in `text` (UTF-8): new output is split
    /// into blocks from there only, not from the shell's first line.
    private var tailLine = 0
    private var tailOffset = 0
    /// The lines the last add split into blocks (the tail's, as a rule).
    private(set) var lastSplitLines = 0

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

    /// The Mac's bytes as they came: a character cut at the end waits for the rest.
    mutating func add(bytes: Data) {
        var all = pendingBytes
        all.append(bytes)
        let keep = Self.incompleteTail(all)
        pendingBytes = keep > 0 ? Data(all.suffix(keep)) : Data()
        if keep > 0 { all.removeLast(keep) }
        if !all.isEmpty { add(String(decoding: all, as: UTF8.self)) }
    }

    /// How many bytes at the end begin a UTF-8 character that isn't all there yet.
    static func incompleteTail(_ data: Data) -> Int {
        let bytes = Array(data.suffix(4))
        var i = bytes.count - 1
        var continuing = 0
        while i >= 0 && bytes[i] & 0xC0 == 0x80 && continuing < 3 {
            continuing += 1
            i -= 1
        }
        guard i >= 0 else { return 0 }
        let lead = bytes[i]
        let needs: Int
        if lead & 0x80 == 0 { needs = 1 }
        else if lead & 0xE0 == 0xC0 { needs = 2 }
        else if lead & 0xF0 == 0xE0 { needs = 3 }
        else if lead & 0xF8 == 0xF0 { needs = 4 }
        else { return 0 }
        let has = continuing + 1
        return has < needs ? has : 0
    }

    mutating func add(_ chunk: String) {
        let clean = Self.plain(pendingEscape + chunk, unfinished: &pendingEscape)
        // (A runaway sequence with no end isn't kept for ever.)
        if pendingEscape.count > 4096 { pendingEscape = "" }
        guard !clean.isEmpty else { return }
        var out = text
        var lineStart = out.lastIndex(of: "\n").map { out.index(after: $0) } ?? out.startIndex
        for char in clean {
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
        var trimmed = 0
        if out.utf8.count > limit, out.count > limit {
            let cut = out.prefix(out.count - limit)
            droppedLines += cut.utf8.reduce(0) { $1 == 10 ? $0 + 1 : $0 }
            trimmed = cut.utf8.count
            out = String(out.suffix(limit))
        }
        text = out
        splitBlocks(trimmed: trimmed)
    }

    /// The blocks again where they changed: from the last block's first line on (output only
    /// ever changes the prompt's line and what follows it), and the first block when old lines
    /// went off the front.
    private mutating func splitBlocks(trimmed: Int) {
        if trimmed > 0 {
            let firstID = droppedLines / Self.blockLines
            if tailLine < droppedLines || tailOffset < trimmed {
                // (The last block itself lost lines: all of them again.)
                tailLine = droppedLines
                tailOffset = 0
                blocks = []
            } else {
                tailOffset -= trimmed
                blocks.removeAll { $0.id < firstID }
                if let first = blocks.first, first.id == firstID, first.id < tailLine / Self.blockLines {
                    let count = (firstID + 1) * Self.blockLines - droppedLines
                    let lines = text.utf8.split(separator: 10, maxSplits: count, omittingEmptySubsequences: false).prefix(count)
                    blocks[0] = Block(id: firstID, text: lines.map { $0.isEmpty ? " " : String(Substring($0)) }.joined(separator: "\n"))
                }
            }
        }
        let utf8 = text.utf8
        let tail = Substring(text)[utf8.index(utf8.startIndex, offsetBy: tailOffset)...]
        let made = Self.split(tail.utf8, firstLine: tailLine)
        let tailID = tailLine / Self.blockLines
        blocks.removeAll { $0.id >= tailID }
        blocks += made.blocks
        tailOffset += made.lastOffset
        tailLine = made.lastLine
        lastSplitLines = made.lines
    }

    static func blocks(of text: String, firstLine: Int) -> [Block] {
        split(Substring(text).utf8, firstLine: firstLine).blocks
    }

    /// The lines of `utf8` before its last (the prompt's, drawn with the typing after it), in
    /// blocks numbered from `firstLine`; and where the last block starts (its first line, and
    /// its UTF-8 offset in `utf8`).
    static func split(_ utf8: Substring.UTF8View, firstLine: Int) -> (blocks: [Block], lastLine: Int, lastOffset: Int, lines: Int) {
        var lines = utf8.split(separator: 10, omittingEmptySubsequences: false)
        lines.removeLast()
        var out: [Block] = []
        var at = 0
        var lastLine = firstLine
        var lastOffset = 0
        while at < lines.count {
            let line = firstLine + at
            let end = min(lines.count, at + blockLines - line % blockLines)
            let text = lines[at..<end].map { $0.isEmpty ? " " : String(Substring($0)) }.joined(separator: "\n")
            out.append(Block(id: line / blockLines, text: text))
            lastLine = line
            lastOffset = utf8.distance(from: utf8.startIndex, to: lines[at].startIndex)
            at = end
        }
        return (out, lastLine, lastOffset, lines.count)
    }

    /// ESC [ … letter (CSI), ESC ] … BEL or ESC \ (OSC: titles), and other ESC x pairs, gone;
    /// other control characters (bell) too, but tab, newline, return and backspace kept.
    static func plain(_ s: String) -> String {
        var rest = ""
        return plain(s, unfinished: &rest)
    }

    /// The same, with an escape sequence `s` ends inside handed back in `unfinished` (for the
    /// next chunk to finish) rather than dropped or printed.
    static func plain(_ s: String, unfinished: inout String) -> String {
        unfinished = ""
        var out = ""
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\u{1B}" {
                let start = i
                i += 1
                guard i < chars.count else { unfinished = String(chars[start...]); break }
                let kind = chars[i]
                i += 1
                var ended = true
                if kind == "[" {
                    ended = false
                    while i < chars.count {
                        let n = chars[i]
                        i += 1
                        if let a = n.asciiValue, (0x40...0x7E).contains(a) { ended = true; break }
                    }
                } else if kind == "]" {
                    ended = false
                    var last: Character = " "
                    while i < chars.count {
                        let n = chars[i]
                        i += 1
                        if n == "\u{7}" || (last == "\u{1B}" && n == "\\") { ended = true; break }
                        last = n
                    }
                }
                if !ended { unfinished = String(chars[start...]); break }
                continue
            }
            i += 1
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

    /// The terminal's largest text size. The rest of the app grows to AX5 (R3-85); the
    /// terminal stops at AX3, where a portrait iPhone still has about 24 columns (at AX5 it
    /// would be 15, and every prompt and listing wraps). Zoom stays for more.
    static let largest = UIContentSizeCategory.accessibilityExtraLarge

    /// A Dynamic Type size for the terminal, no further than `largest`'s: `scaled` is the
    /// @ScaledMetric's value, `base` the size it scaled.
    static func capped(_ scaled: CGFloat, base: CGFloat) -> CGFloat {
        min(scaled, EdenType.scaled(base, at: largest))
    }

    /// Scrolled to the end (within a line of it): new output keeps it there.
    static func atEnd(offset: CGFloat, visible: CGFloat, content: CGFloat) -> Bool {
        offset + visible >= content - 24
    }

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
            switch ArtifactWebView.policy(for: action.request.url, mainFrame: action.targetFrame?.isMainFrame ?? true) {
            case .allow:
                return .allow
            case .safari(let url):
                await UIApplication.shared.open(url)
                return .cancel
            case .cancel:
                return .cancel
            }
        }
    }

    enum Navigation: Equatable {
        case allow
        case safari(URL)
        case cancel
    }

    /// Only the artifact's own page (loadHTMLString's about:blank, its frames' data and blank
    /// pages) shows here. Any web page the page goes to, by a link or by its script (location,
    /// window.open), opens in Safari, never inside Eden Code; other schemes go nowhere.
    nonisolated static func policy(for url: URL?, mainFrame: Bool) -> Navigation {
        guard let url, let scheme = url.scheme?.lowercased() else { return .allow }
        switch scheme {
        case "about": return .allow
        case "data", "blob": return mainFrame ? .cancel : .allow
        case "http", "https": return mainFrame ? .safari(url) : .allow  // (a frame inside the page stays in it)
        default: return .cancel
        }
    }
}
