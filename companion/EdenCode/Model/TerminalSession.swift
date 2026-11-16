import Foundation
import Observation
import SwiftUI

/// One session's shell on the Mac, as the terminal pane shows it (TerminalPane): opening it
/// (once, however many ask at the same time), reading what it prints, typing into it in order,
/// sizing it to the iPhone's screen, the last lines sent to the session, and a new shell once it
/// ended. The view draws it; this keeps it.
@MainActor
@Observable
final class TerminalSession {
    let sessionID: Int
    /// The iPhone's: sized to its screen (fit); the iPad's is 100 × 32.
    let phone: Bool
    @ObservationIgnored var backend: (any CodeBackend)?

    private(set) var term: String?
    private(set) var screen = TerminalText()
    /// Why there's no terminal (it couldn't open, or reads kept failing).
    private(set) var problem: String?
    /// The shell ended (exit): nothing more is typed into it; a new one can start.
    private(set) var exited = false
    /// Being opened on the Mac: what's typed waits in the line.
    private(set) var opening = false
    /// The last lines on their way to the session.
    private(set) var sending = false
    /// Why the last lines didn't reach the session, or a keystroke didn't reach the shell.
    var sendProblem: String?

    @ObservationIgnored private var next = 0
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var resizing: Task<Void, Never>?
    /// The columns and rows the Mac has (the iPhone's, from the screen's size).
    @ObservationIgnored private(set) var sentGrid: [Int] = []
    /// Keystrokes on their way, in order, one at a time.
    @ObservationIgnored private var writes: [String] = []
    @ObservationIgnored private var writing: Task<Void, Never>?
    /// How long a size waits to settle before it's sent (rotating sends one, not one per frame).
    @ObservationIgnored var settle: Duration = .milliseconds(250)
    /// The pause between failed reads (the tests' are short).
    @ObservationIgnored var pause: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    init(sessionID: Int, phone: Bool, backend: (any CodeBackend)? = nil) {
        self.sessionID = sessionID
        self.phone = phone
        self.backend = backend
    }

    /// The shell can take what's typed.
    var ready: Bool { term != nil && !exited }

    // MARK: Opening

    /// Opens the shell on the Mac, once: an unlock and the console's own start asking at the
    /// same time make one shell, not two.
    func start() async {
        guard term == nil, !opening, let backend else { return }
        opening = true
        defer { opening = false }
        do {
            let opened = try await backend.termOpen(id: sessionID)
            term = opened.term
            next = opened.next
            problem = nil
            exited = false
            reading?.cancel()
            reading = Task { [weak self] in await self?.read(backend, term: opened.term) }
            sentGrid = []
            if !phone { try? await backend.termResize(term: opened.term, cols: 100, rows: 32) }  // (the iPhone's: fit)
        } catch {
            problem = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription
        }
    }

    /// A new shell, after the last one ended or couldn't be read ("Start a new shell", "Try again").
    func restart() async {
        reading?.cancel()
        reading = nil
        if let term, let backend, !exited { Task { try? await backend.termClose(term: term) } }
        term = nil
        exited = false
        problem = nil
        sendProblem = nil
        writes = []
        if !screen.text.isEmpty && !screen.text.hasSuffix("\n") { screen.add("\n") }
        await start()
    }

    /// Stops reading (the pane went); the shell keeps running on the Mac.
    func stopReading() {
        reading?.cancel()
        reading = nil
        resizing?.cancel()
    }

    /// Ends the shell on the Mac (the ✕, confirmed).
    func close() {
        reading?.cancel()
        reading = nil
        if let term, let backend { Task { try? await backend.termClose(term: term) } }
        term = nil
        writes = []
        screen = TerminalText()
    }

    private func read(_ backend: any CodeBackend, term: String) async {
        var failures = 0
        while !Task.isCancelled {
            do {
                let chunk = try await backend.termRead(term: term, after: next, wait: 20)
                guard !Task.isCancelled, self.term == term else { return }
                failures = 0
                next = chunk.next
                if chunk.dropped { screen.add("\n[…earlier output dropped…]\n") }
                let bytes = chunk.bytes
                if !bytes.isEmpty { screen.add(bytes: bytes) }
                if chunk.exited {
                    exited = true
                    writes = []
                    return
                }
            } catch {
                if Task.isCancelled { return }
                failures += 1
                if failures > 5 { problem = EdenCodeProblem(error, online: true)?.text ?? error.localizedDescription; return }
                try? await pause(.seconds(Double(failures)))
            }
        }
    }

    // MARK: Typing

    /// Types into the shell. False while there's no shell to take it (opening, or ended): the
    /// line stays where it was typed.
    @discardableResult
    func send(_ text: String) -> Bool {
        guard ready, !text.isEmpty else { return false }
        writes.append(text)
        guard writing == nil else { return true }
        writing = Task { [weak self] in
            while let self, !self.writes.isEmpty, let term = self.term, let backend = self.backend {
                let text = self.writes.removeFirst()
                do {
                    try await backend.termWrite(term: term, data: text)
                } catch {
                    self.writes = []
                    self.sendProblem = "That didn’t reach your Mac’s shell. " + (EdenCodeProblem.describe(error) ?? "")
                }
            }
            self?.writing = nil
        }
        return true
    }

    /// The bytes a hardware keyboard's key sends (Ctrl-letters, Esc, Tab, the arrows), or nil
    /// for keys the text field types itself.
    nonisolated static func bytes(for key: KeyEquivalent, characters: String, modifiers: EventModifiers) -> String? {
        switch key {
        case .escape: return "\u{1B}"
        case .tab: return "\t"
        case .upArrow: return "\u{1B}[A"
        case .downArrow: return "\u{1B}[B"
        case .rightArrow: return "\u{1B}[C"
        case .leftArrow: return "\u{1B}[D"
        default: break
        }
        guard modifiers.contains(.control) else { return nil }
        let letter = characters.isEmpty ? String(key.character) : characters
        guard letter.count == 1, let ascii = letter.lowercased().unicodeScalars.first?.value else { return nil }
        switch ascii {
        case 0x61...0x7A: return String(UnicodeScalar(UInt8(ascii - 0x60)))  // Ctrl-A … Ctrl-Z
        case 0x5B: return "\u{1B}"  // Ctrl-[
        case 0x5C: return "\u{1C}"  // Ctrl-\
        case 0x5D: return "\u{1D}"  // Ctrl-]
        default: return nil
        }
    }

    // MARK: Sizing

    /// The iPhone's shell sized to `space` (what's left inside the console's padding), once the
    /// size settles. A size that goes back to the one the Mac has drops the one still waiting.
    func fit(_ space: CGSize, size: CGFloat) {
        guard phone, let term, let backend, space.width > 0, space.height > 0 else { return }
        let grid = Term.grid(CGSize(width: space.width - 24, height: space.height - 20), size: size)
        resizing?.cancel()
        guard sentGrid != [grid.cols, grid.rows] else { return }
        let settle = settle
        resizing = Task { [weak self] in
            try? await Task.sleep(for: settle)
            guard !Task.isCancelled, let self else { return }
            do {
                try await backend.termResize(term: term, cols: grid.cols, rows: grid.rows)
                if !Task.isCancelled { self.sentGrid = [grid.cols, grid.rows] }
            } catch {
                // (Not taken: the next fit sends it again.)
                self.sentGrid = []
            }
        }
    }

    // MARK: To the session

    /// The terminal's last 60 lines, to the session as a message (the Mac's "Send to Eden
    /// Code"). True once the Mac took them; false (with why) when they didn't go. Once at a time.
    func sendToSession() async -> Bool {
        let lines = screen.text.split(separator: "\n", omittingEmptySubsequences: false).suffix(60).joined(separator: "\n")
        guard !sending, !lines.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let backend else { return false }
        sending = true
        sendProblem = nil
        defer { sending = false }
        do {
            let ok = try await backend.send(id: sessionID, text: "From the terminal:\n```\n\(lines)\n```")
            guard ok.ok else {
                sendProblem = ok.said.isEmpty ? "The session didn’t take it." : ok.said
                return false
            }
            return true
        } catch {
            sendProblem = EdenCodeProblem.describe(error) ?? error.localizedDescription
            return false
        }
    }
}
