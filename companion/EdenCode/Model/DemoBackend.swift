import Foundation

/// "Try a demo" (the pairing screen) and the debug screenshots: sample data for every screen,
/// as a Mac would answer it, so App Review (or anyone without a Mac yet) can use every screen.
/// It is in Release builds on purpose, and it is safe: nothing here touches the network. Its
/// "Macs" live at `.invalid` addresses (RFC 6761: never resolve), are never saved to the
/// Keychain, and the store keeps push, Live Activities, the relay and the widget away from
/// them (EdenCodeStore.demo). Answers, sends and keep/undo only change this sample state.
final class DemoBackend: CodeBackend, @unchecked Sendable {
    static let shared = DemoBackend()

    static let macs: [Pairing] = [
        Pairing(baseURL: URL(string: "https://demo-macbook-air.invalid:8765")!, token: "demo", macName: "Demo MacBook Air",
                deviceName: "Demo iPhone", pairedAt: Date(), fingerprint: String(repeating: "ab", count: 32)),
        Pairing(baseURL: URL(string: "https://demo-mac-studio.invalid:8765")!, token: "demo", macName: "Demo Mac Studio",
                deviceName: "Demo iPhone", pairedAt: Date(), fingerprint: String(repeating: "cd", count: 32)),
    ]

    private let lock = NSLock()
    /// The demo's changes the owner kept: the third one in share.js, and the two files in
    /// the 06-changes mockup that are kept already.
    static let keptAtFirst: Set<String> = ["h3", "h4", "h6"]
    private var kept: Set<String> = DemoBackend.keptAtFirst
    /// Changes undone (Undo, Discard) or committed: they leave the demo's view.
    private var gone: Set<String> = []
    /// Cards answered in the demo (they leave the Inbox and their session moves on).
    private var answered: Set<String> = []
    /// What the owner typed into each demo session, with the demo's reply.
    private var sent: [Int: [PhoneEntry]] = [:]
    /// Background jobs stopped in the demo (they leave the line above the input bar).
    private var stoppedJobs: Set<String> = []
    /// When this demo began: its sessions' times count back from then, so the home view it
    /// answers stays the same from one poll to the next until something in it changes, as a
    /// Mac's does (counted from each poll, the demo redrew the session screen every 5 s).
    private var origin = Date()

    /// Back to the sample state (each "Try a demo" starts fresh).
    func reset() {
        lock.withLock {
            kept = Self.keptAtFirst
            gone = []
            answered = []
            sent = [:]
            stoppedJobs = []
            origin = Date()
        }
    }

    private var version: String {
        lock.withLock { "demo-\(answered.count)-\(sent.values.map(\.count).reduce(0, +))-\(kept.count)-\(stoppedJobs.count)-\(gone.count)" }
    }

    /// The demo's background jobs, oldest first as a Mac sends them: GChat's session runs four
    /// (they fold into one line), "VoiceOver labels" two (they sit on the line).
    static let jobs: [Int: [PhoneView.Job]] = [
        5: [PhoneView.Job(id: "b1", name: "npm test -- --watch", kind: "local_bash", last: "Bash"),
            PhoneView.Job(id: "b2", name: "Simulator: iPhone 17 Pro", kind: "local_bash", last: "Read"),
            PhoneView.Job(id: "b3", name: "Review the share flow", kind: "local_agent", last: "Grep"),
            PhoneView.Job(id: "b4", name: "tail -f server.log", kind: "local_bash")],
        7: [PhoneView.Job(id: "b5", name: "VoiceOver audit", kind: "local_agent", last: "Read"),
            PhoneView.Job(id: "b6", name: "xcodebuild test", kind: "local_bash", last: "Bash")],
    ]

    /// The G mockups' sessions (GDrawer.dc.html): one waits on the owner, two work, the rest
    /// are done today, yesterday and earlier.
    var homeNow: PhoneHome {
        let now = lock.withLock { origin }
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? ago(1440)
        let done = lock.withLock { answered }
        let waiting = [Self.migrationCard, Self.questionCard].filter { !done.contains($0.id) }
        return PhoneHome(
            sessions: [
                PhoneSummary(id: 5, title: "Fix share-sheet crash", project: "askeden", status: .working, mode: "ask",
                             modeLabel: "Manual", model: "Opus 5.5", costUSD: 1.42, updatedAt: ago(2)),
                PhoneSummary(id: 6, title: "Passkey sign-in", project: "askeden", status: waiting.isEmpty ? .working : .needsYou, mode: "edits",
                             modeLabel: "Accept edits", model: "Sonnet 5.5", costUSD: 0.61, updatedAt: ago(9)),
                PhoneSummary(id: 4, title: "Chat list redesign", project: "eden messenger", status: .done, model: "Sonnet 5.5", costUSD: 0.38, updatedAt: ago(25)),
                // A long one at rest (the owner's TestFlight 2 screenshots): it scrolls under the
                // header and must end above the input bar; the drawer says "Resting", not "Waiting".
                PhoneSummary(id: 11, title: "Resume after restart", project: "jarvis", status: .resting, model: "Model Router",
                             costUSD: 0.84, updatedAt: ago(70)),
                PhoneSummary(id: 7, title: "VoiceOver labels", project: "askeden", status: .working, model: "Opus 5.5", costUSD: 0.20, updatedAt: ago(40)),
                PhoneSummary(id: 3, title: "No-zoom lock for iPad", project: "askeden", status: .done, model: "Sonnet 5.5", costUSD: 0.52, updatedAt: yesterday),
                PhoneSummary(id: 8, title: "Router log cleanup", project: "jarvis", status: .done, model: "Haiku 5", costUSD: 0.09, updatedAt: yesterday.addingTimeInterval(-3600)),
                PhoneSummary(id: 9, title: "README refresh", project: "jarvis", status: .done, model: "Haiku 5", costUSD: 0.05, updatedAt: ago(60 * 24 * 3)),
                PhoneSummary(id: 10, title: "Windows installer check", project: "jarvis", status: .failed, model: "Opus 5.5", costUSD: 2.10, updatedAt: ago(60 * 24 * 6)),
            ],
            attention: waiting,
            pinned: nil,
            exterminator: []
        )
    }

    static let migrationCard = PhoneCard(
        approval: Approval(id: "c-migrate", question: "Can I add the passkeys table?",
                           detail: "wrangler d1 migrations apply eden --remote",
                           choices: [ApprovalChoice(id: "allow", label: "Allow"), ApprovalChoice(id: "always", label: "Always allow migrations in this project"),
                                     ApprovalChoice(id: "deny", label: "Deny")],
                           source: .code, taskID: 6),
        faceID: true, tool: "Bash")

    static var questionCard: PhoneCard {
        var approval = Approval(id: "c-question", question: "Which sign-in should the button use?",
                                detail: "", choices: [ApprovalChoice(id: "opt0", label: "Passkey first"), ApprovalChoice(id: "opt1", label: "Email link first"),
                                                      ApprovalChoice(id: "deny", label: "Skip")], source: .code, taskID: 6)
        approval.askKind = "question"
        return PhoneCard(approval: approval, tool: "AskUserQuestion")
    }

    var optionsNow: PhoneOptions {
        PhoneOptions(
            // As a Mac answers (docs/eden-code-phone.md): Model Router first, then the Mac's
            // headings; the Moonshot rows as an older Mac sent them, raw ids and its provider's name.
            models: [PhoneOptions.Model(ref: "router", name: "Model Router", note: "Picks the model and effort for each message", router: true),
                     PhoneOptions.Model(ref: "claude:opus", name: "Claude Opus 5.5", group: "Anthropic Claude"),
                     PhoneOptions.Model(ref: "claude:sonnet", name: "Claude Sonnet 5.5", group: "Anthropic Claude"),
                     PhoneOptions.Model(ref: "custom:gpt", name: "GPT-6.1 Sol", group: "OpenAI GPT"),
                     PhoneOptions.Model(ref: "eden:gemini-4-argon", name: "Gemini 4 Argon", group: "Google Gemini", needsKey: true,
                                        note: "Needs a Google Gemini API key"),
                     PhoneOptions.Model(ref: "custom:k26", name: ModelMenu.friendly("kimi-k2.6"), group: "Moonshot"),
                     PhoneOptions.Model(ref: "custom:k27", name: ModelMenu.friendly("kimi-k2.7-code"), group: "Moonshot"),
                     PhoneOptions.Model(ref: "custom:k27h", name: ModelMenu.friendly("kimi-k2.7-code-highspeed"), group: "Moonshot"),
                     PhoneOptions.Model(ref: "custom:qwen", name: "Qwen3", group: "On this Mac")],
            projects: [PhoneOptions.Project(name: "askeden", branch: "main", running: 2),
                       PhoneOptions.Project(name: "eden messenger", branch: "redesign", running: 0),
                       PhoneOptions.Project(name: "jarvis", branch: "eden-code-hardening", running: 1)],
            defaultModel: "claude:opus")
    }

    var usageNow: PhoneUsage {
        PhoneUsage(today: 4.51, dayCap: 20, recent: (1...7).map { PhoneUsage.Day(day: "2026-10-\(9 + $0)", total: Double($0) * 0.9) },
                   windows: [PhoneUsage.Window(kind: "five_hour", percent: 38), PhoneUsage.Window(kind: "seven_day", percent: 61)])
    }

    var todosNow: PhoneTodos {
        PhoneTodos(cards: [
            PhoneTodoCard(id: "t1", project: "askeden", title: "Dark mode for the pricing page", prompt: "Add a dark mode to /pricing", mode: "edits"),
            PhoneTodoCard(id: "t2", project: "askeden", title: "Lighthouse to 95+", prompt: "Raise the Lighthouse score", mode: "ask", state: "queued"),
            PhoneTodoCard(id: "t3", project: "eden messenger", title: "Rewrite the build scripts", prompt: "Move the build to Bun", mode: "auto"),
            PhoneTodoCard(id: "t4", project: "eden messenger", title: "Typing indicator", prompt: "Show who is typing", mode: "ask", state: "started", taskID: 3),
        ])
    }

    func view(_ id: Int) -> PhoneView {
        var v = PhoneView(id: id)
        let summary = homeNow.sessions.first { $0.id == id }
        v.title = summary?.title ?? "Fix share-sheet crash"
        v.project = summary?.project ?? "askeden"
        v.status = summary?.status ?? .working
        v.mode = summary?.mode ?? "ask"
        v.modeLabel = CodeModes.name(v.mode)
        v.model = "claude:opus"
        v.modelLabel = summary?.model ?? "Opus 5.5"
        v.doing = v.status == .working ? "Running tests · 3 of 41" : ""
        #if DEBUG
        if id == 99 {
            // Not in the demo's list: -EDENCODEOpen session:99 opens it, to read back through
            // a long session (pages, scrolling) in the simulator.
            v.title = "A long session"
            v.status = .done
            v.doing = ""
            v.entries = Self.veryLong
            v.next = v.entries.last?.i ?? 0
            v.v = version
            if EdenDebug.stream {
                // -EDENCODEStream YES: it works on, writing a reply a few words at a time.
                let words = streamed
                v.status = .working
                v.doing = "Writing"
                v.live = Self.streamWords.prefix(words).joined(separator: " ")
                v.v = version + "-\(words)"
            }
            return v
        }
        #endif
        if id == 11 {
            v.model = "router"
            v.modelLabel = "Model Router"
            v.router = true
            v.routedLabel = "Claude Sonnet 5.5"
            v.entries = Self.longTranscript
        } else if id == 6 {
            // GAsk.dc.html
            v.entries = [
                PhoneEntry(i: 1, role: .user, text: "Add passkey sign-in to the site."),
                PhoneEntry(i: 2, role: .assistant, text: "Done with the code. The last step is the database: I need to add one table for passkeys."),
                PhoneEntry(i: 3, role: .tool, text: "Wrote the sign-in flow"),
                PhoneEntry(i: 4, role: .tool, text: "24 tests passed"),
            ]
        } else {
            // GChat.dc.html
            v.entries = [
                PhoneEntry(i: 1, role: .user, text: "The share sheet crashes when I share a chat with a photo. Fix it and prove it in the simulator."),
                PhoneEntry(i: 2, role: .assistant, text: "On it. I reproduced the crash: the photo goes to the share sheet before its upload finishes, so the link is empty."),
                PhoneEntry(i: 3, role: .tool, text: "Read share.js and ShareSheet.swift"),
                PhoneEntry(i: 4, role: .tool, text: "Reproduced it in the iPhone simulator"),
                PhoneEntry(i: 5, role: .tool, text: "Fixed it in 2 files"),
                PhoneEntry(i: 6, role: .assistant, text: "Now it waits for the upload and falls back to the photo on the phone. Running the tests to make sure nothing else broke."),
            ]
            if v.status == .working { v.entries.append(PhoneEntry(i: 7, role: .tool, text: "Running tests · 3 of 41…")) }
        }
        v.cards = homeNow.attention.filter { $0.taskID == id }
        v.entries += lock.withLock { sent[id] ?? [] }
        let stopped = lock.withLock { stoppedJobs }
        v.background = (Self.jobs[id] ?? []).filter { !stopped.contains($0.id) }
        v.next = v.entries.last?.i ?? 0
        v.v = version
        return v
    }

    /// The owner's screenshot's session, long enough to scroll.
    static let longTranscript: [PhoneEntry] = {
        var out = [
            PhoneEntry(i: 1, role: .user, text: "Pick up where we left off before the restart."),
            PhoneEntry(i: 2, role: .assistant, text: "Hi, I'm back. Reading the to-do list and the last session's notes first so I don't redo anything."),
            PhoneEntry(i: 3, role: .tool, text: "Reading TODO.md"),
            PhoneEntry(i: 4, role: .tool, text: "Read ROADMAP.md"),
        ]
        let lines = ["The installer check passed on the Windows runner.", "The phone's pairing sheet now scans the QR code.",
                     "Two tests were flaky; I made them wait for the server instead of sleeping.", "The receipts screen loads the last five turns."]
        for (n, line) in lines.enumerated() {
            out.append(PhoneEntry(i: 5 + n * 2, role: .assistant, text: line))
            out.append(PhoneEntry(i: 6 + n * 2, role: .tool, text: "Ran the tests (\(40 + n) passed)"))
        }
        out.append(PhoneEntry(i: 20, role: .user, text: "And after a restart?"))
        out.append(PhoneEntry(i: 21, role: .assistant, text: "Back after the restart: it picks up where it left off, with the same session, the same model and the queue as it was."))
        return out
    }()

    #if DEBUG
    /// -EDENCODEStream: when the stream began, and its words (12 a second, 600 at most).
    private let streamStart = Date()
    static let streamWords = (1...600).map { "word\($0)" }
    private var streamed: Int { min(Self.streamWords.count, Int(Date().timeIntervalSince(streamStart) * 12)) }

    /// 640 entries of every kind and length, numbered in their words, for reading back.
    static let veryLong: [PhoneEntry] = {
        var out: [PhoneEntry] = []
        var i = 0
        for turn in 1...80 {
            i += 1
            out.append(PhoneEntry(i: i, role: .user, text: "Message \(i): turn \(turn), what's next?"))
            for step in 1...(turn % 4 + 2) {
                i += 1
                out.append(PhoneEntry(i: i, role: .tool, text: "Step \(i): ran check \(step) of turn \(turn)"))
            }
            i += 1
            let long = turn % 3 == 0
                ? " It took a few tries: the first run timed out, the second found a **flaky** test, and the third passed with `npm test` in *under a minute*. See [the notes](https://example.com) for the rest."
                : ""
            out.append(PhoneEntry(i: i, role: .assistant, text: "Reply \(i): turn \(turn) is **done**.\(long)"))
        }
        return out
    }()
    #endif

    /// The fix's four files, as the 06-changes mockups draw them (+60 −6): share.js's three
    /// changes (the third kept), ShareSheet.swift kept, upload.js to review, and the new
    /// test file kept. Undone or committed changes leave; a file with none left goes.
    var changesNow: PhoneChanges {
        let (kept, gone) = lock.withLock { (self.kept, self.gone) }
        func hunk(_ id: String, _ n: Int, old: Int, new: Int, _ header: String, _ place: String, _ raw: [[String]]) -> PhoneChanges.Hunk {
            PhoneChanges.Hunk(id: id, n: n, newStart: new, oldStart: old, header: header,
                              lines: PhoneChanges.Line.number(raw, oldStart: old, newStart: new), kept: kept.contains(id), place: place)
        }
        var files: [(path: String, status: String, hunks: [PhoneChanges.Hunk])] = [
            ("web/chat/share.js", "M", [
                hunk("h1", 1, old: 39, new: 39, "async function share(chat)", "share", Self.shareOne),
                hunk("h2", 2, old: 60, new: 61, "function shareFailed(err)", "shareFailed", Self.shareTwo),
                hunk("h3", 3, old: 84, new: 87, "export function canShare(chat)", "canShare", Self.shareThree),
            ]),
            ("ios/ShareSheet.swift", "M", [hunk("h4", 4, old: 12, new: 12, "struct ShareSheet: UIViewControllerRepresentable", "ShareSheet", Self.sheet)]),
            ("web/chat/upload.js", "M", [hunk("h5", 5, old: 18, new: 18, "export function upload(image)", "upload", Self.upload)]),
            ("web/chat/tests/share.test.js", "A", [hunk("h6", 6, old: 0, new: 1, "", "", Self.test)]),
        ]
        #if DEBUG
        if EdenDebug.bigDiff {
            files.append(("web/chat/generated.js", "M", (0..<40).map { k in
                hunk("g\(k + 1)", 7 + k, old: 1 + k * 150, new: 1 + k * 150, "export function block\(k + 1)()", "block\(k + 1)",
                     (1...100).map { ["+", "  rows.push({ block: \(k + 1), line: \($0), text: 'generated line \($0) of block \(k + 1)' });"] })
            }))
        }
        #endif
        return PhoneChanges(id: 5, view: "turn", files: files.compactMap { file in
            let left = file.hunks.filter { !gone.contains($0.id) }
            guard !left.isEmpty else { return nil }
            let lines = left.flatMap(\.lines)
            return PhoneChanges.File(path: file.path, status: file.status, added: lines.filter { $0.kind == .added }.count,
                                     removed: lines.filter { $0.kind == .removed }.count, hunks: left)
        })
    }

    static let shareOne = [
        [" ", "export async function share(chat) {"],
        [" ", "  if (!chat.image) return shareText(chat);"],
        ["-", "  const url = chat.image?.remoteUrl;"],
        ["+", "  const img = await chat.image?.uploaded();"],
        ["+", "  const url = img?.remoteUrl ?? img?.localFile;"],
        [" ", "  return navigator.share({ url, title });"],
        [" ", "}"],
    ]
    static let shareTwo = [
        [" ", "function shareFailed(err) {"],
        ["-", "  console.error(err);"],
        ["+", "  if (err.name === 'AbortError') return;"],
        ["+", "  toast(\"Couldn't share the photo.\");"],
        ["+", "  track('share_failed', err.name);"],
        [" ", "}"],
    ]
    static let shareThree = [
        [" ", "export function canShare(chat) {"],
        ["-", "  return !!navigator.share;"],
        ["+", "  if (!navigator.share) return false;"],
        ["+", "  return !chat.image || chat.image.ready;"],
        [" ", "}"],
        [" ", ""],
        ["+", "export function shareLabel(chat) {"],
        ["+", "  if (!chat.image) return 'Share';"],
        ["+", "  if (!chat.image.ready) return 'Uploading…';"],
        ["+", "  return 'Share photo';"],
        ["+", "}"],
        ["+", ""],
        ["+", "// A photo shares once it's uploaded: never the file on this phone."],
    ]
    static let sheet = [
        [" ", "    func makeUIViewController(context: Context) -> UIActivityViewController {"],
        ["-", "        UIActivityViewController(activityItems: [url!], applicationActivities: nil)"],
        ["+", "        guard let url else {"],
        ["+", "            return UIActivityViewController(activityItems: [text], applicationActivities: nil)"],
        ["+", "        }"],
        ["+", "        // The photo's link, once its upload is done (share.js waits for it)."],
        ["+", "        let items: [Any] = [url, text]"],
        ["+", "        return UIActivityViewController(activityItems: items, applicationActivities: nil)"],
        [" ", "    }"],
    ]
    static let upload = [
        [" ", "export function upload(image) {"],
        ["-", "  const body = image.blob;"],
        ["-", "  return fetch(UPLOAD_URL, { method: 'POST', body });"],
        ["+", "  image.ready = false;"],
        ["+", "  image.task = fetch(UPLOAD_URL, { method: 'POST', body: image.blob })"],
        ["+", "    .then((r) => r.json())"],
        ["+", "    .then(({ url }) => {"],
        ["+", "      image.remoteUrl = url;"],
        ["+", "      image.ready = true;"],
        ["+", "      return image;"],
        ["+", "    });"],
        ["+", "  return image.task;"],
        [" ", "}"],
    ]
    static let test: [[String]] = [
        "import { share, canShare, shareLabel } from '../share.js';",
        "import { describe, it, expect, vi } from 'vitest';",
        "describe('share', () => {",
        "  it('waits for the photo to upload', async () => {",
        "    const uploaded = vi.fn().mockResolvedValue({ remoteUrl: 'https://x/p.jpg' });",
        "    navigator.share = vi.fn();",
        "    await share({ image: { uploaded }, title: 'Chat' });",
        "    expect(uploaded).toHaveBeenCalled();",
        "    expect(navigator.share).toHaveBeenCalledWith(",
        "      expect.objectContaining({ url: 'https://x/p.jpg' }),",
        "    );",
        "  });",
        "",
        "  it('shares the text when there is no photo', async () => {",
        "    navigator.share = vi.fn();",
        "    await share({ text: 'hi', title: 'Chat' });",
        "    expect(navigator.share).toHaveBeenCalled();",
        "  });",
        "});",
        "",
        "describe('canShare', () => {",
        "  it('waits for the photo', () => {",
        "    navigator.share = vi.fn();",
        "    expect(canShare({ image: { ready: false } })).toBe(false);",
        "    expect(canShare({ image: { ready: true } })).toBe(true);",
        "  });",
        "",
        "  it('labels the button', () => {",
        "    expect(shareLabel({ image: { ready: false } })).toBe('Uploading…');",
        "  });",
        "});",
    ].map { ["+", $0] }

    /// The unchanged lines between two changes, when a fold is opened (sample code: the demo
    /// has no files).
    static func unchanged(_ path: String, start: Int, end: Int) -> [String] {
        let sample = [
            "", "function shareText(chat) {", "  return navigator.share({ text: chat.text, title: chat.title });", "}", "",
            "function title(chat) {", "  return chat.title || 'A chat from Eden';", "}", "",
            "export function shareable(chat) {", "  return Boolean(chat.text || chat.image);", "}",
        ]
        return (start...max(start, end)).map { sample[($0 - start) % sample.count] }
    }

    static let receipt = PhoneReceipt(i: 7, text: "Proof · Changed 4 files · tests passed (41)", risk: "low", why: "small, tested change", fileCount: 4, rows: [
        .init(mark: .good, text: "41 tests passed"), .init(mark: .good, text: "7 of 9 mutants caught"),
        .init(mark: .good, text: "Security scan clean"), .init(mark: .good, text: "Checked in simulator"),
        .init(mark: .warn, text: "1 assumption"), .init(mark: .good, text: "Guardrails held"),
    ], cost: 0.38, seconds: 372, model: "Claude Opus 5.5")

    // MARK: - CodeBackend

    func home() async throws -> PhoneHome { homeNow }
    func options() async throws -> PhoneOptions { optionsNow }
    func session(id: Int, after: Int, seen: Int, v: String, wait: Int) async throws -> PhoneView {
        try await waitForChange(id, from: v, wait: wait)
        var view = view(id)
        if after > 0 { view.entries = view.entries.filter { $0.i > after } }
        return view
    }
    /// Newest first, as a Mac with code_phone.view's tail answers.
    func session(id: Int, after: Int, seen: Int, v: String, wait: Int, tail: Int, before: Int) async throws -> PhoneView {
        guard tail > 0, before > 0 || after == 0 else {
            return try await session(id: id, after: after, seen: seen, v: v, wait: wait)
        }
        if before == 0 { try await waitForChange(id, from: v, wait: wait) }
        #if DEBUG
        if before > 0 || v.isEmpty, EdenDebug.pageDelay > 0 { try await Task.sleep(for: .milliseconds(EdenDebug.pageDelay)) }
        #endif
        var view = view(id)
        let found = before > 0 ? view.entries.filter { $0.i < before } : view.entries
        view.entries = Array(found.suffix(tail))
        view.before = found.count > tail ? view.entries.first?.i ?? 0 : 0
        return view
    }

    /// A long poll that already has what the session shows waits, as a Mac would, until that
    /// changes (a message sent, a card answered, a job stopped, the next streamed words) or its
    /// wait is up. It used to sleep the whole wait: in the demo a message sent showed up to
    /// 25 s later, a stopped job stayed as long.
    private func waitForChange(_ id: Int, from v: String, wait: Int) async throws {
        guard wait > 0, v == shown(id) else { return }
        let end = Date().addingTimeInterval(Double(min(wait, 25)))
        while Date() < end {
            try await Task.sleep(for: .milliseconds(250))
            if shown(id) != v { return }
        }
    }

    /// The v of what the session shows now (its view's).
    private func shown(_ id: Int) -> String {
        #if DEBUG
        if streams(id) { return version + "-\(streamed)" }
        #endif
        return version
    }

    /// The session streams a reply now (-EDENCODEStream, the long session only).
    private func streams(_ id: Int) -> Bool {
        #if DEBUG
        return EdenDebug.stream && id == 99
        #else
        return false
        #endif
    }

    func send(id: Int, text: String) async throws -> PhoneOK {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return PhoneOK(ok: true) }
        lock.withLock {
            var list = sent[id] ?? []
            let next = 100 + list.count * 2
            list.append(PhoneEntry(i: next, role: .user, text: trimmed))
            list.append(PhoneEntry(i: next + 1, role: .assistant, text: Self.demoReply))
            sent[id] = list
        }
        return PhoneOK(ok: true)
    }
    func send(id: Int, text: String, pictures: [CodeAttachment]) async throws -> PhoneOK { try await send(id: id, text: text) }

    /// What the demo answers a message with: it says plainly that nothing ran.
    static let demoReply = "This is the demo, so nothing ran. Paired with your Mac, Eden Code would start on this there and show its progress here."
    /// Steered: the words go into the running step (they show in the transcript, as a Mac's do).
    func steer(id: Int, text: String) async throws -> PhoneOK {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return PhoneOK(ok: true) }
        lock.withLock {
            var list = sent[id] ?? []
            list.append(PhoneEntry(i: 100 + list.count * 2, role: .user, text: trimmed))
            sent[id] = list
        }
        return PhoneOK(ok: true, steered: true)
    }
    func stop(id: Int) async throws -> PhoneOK { PhoneOK(ok: true) }
    func answer(card: String, choice: String, feedback: String?) async throws -> PhoneOK {
        lock.withLock { _ = answered.insert(card) }
        return PhoneOK(ok: true)
    }
    func setMode(id: Int, mode: String) async throws -> PhoneOK { PhoneOK(ok: true) }
    func setModel(id: Int, ref: String) async throws -> PhoneOK { PhoneOK(ok: true) }
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?) async throws -> PhoneOK { PhoneOK(ok: true, id: 5) }
    func land(id: Int) async throws -> PhoneOK { PhoneOK(ok: true, said: "Confirm on its card.") }
    func discard(id: Int) async throws -> PhoneOK { PhoneOK(ok: true, said: "Confirm on its card.") }
    func unpin() async throws -> PhoneOK { PhoneOK(ok: true) }
    func changes(id: Int, view: String) async throws -> PhoneChanges { changesNow }
    func hunk(id: Int, hunks: [String], action: String, view: String) async throws -> PhoneHunkResult {
        let undone = lock.withLock {
            var undone = 0
            for hunk in hunks {
                switch action {
                case "keep": kept.insert(hunk)
                case "unkeep": kept.remove(hunk)
                default:
                    // (as a Mac: a new file is never undone a change at a time)
                    if hunk != "h6" && gone.insert(hunk).inserted { undone += 1 }
                    kept.remove(hunk)
                }
            }
            return undone
        }
        let said = action == "undo" ? "Undid \(undone) change\(undone == 1 ? "" : "s")." : ""
        let data = try JSONEncoder().encode(["ok": JSONValue.bool(true), "said": .string(said)])
        var result = try JSONDecoder().decode(PhoneHunkResult.self, from: data)
        result.changes = changesNow
        return result
    }

    func changedFile(id: Int, view: String, path: String) async throws -> PhoneChanges.File? {
        changesNow.files.first { $0.path == path }
    }

    /// Commit, as a Mac does: the session's changes go into a commit and leave its view.
    func commit(id: Int, message: String, view: String) async throws -> PhoneCommitResult {
        let subject = message.split(separator: "\n").first.map(String.init) ?? message
        lock.withLock { gone.formUnion(["h1", "h2", "h3", "h4", "h5", "h6"]) }
        return PhoneCommitResult(ok: true, said: "Committed 3f2a9c1: \(subject)")
    }

    func commitMessage(id: Int, view: String) async throws -> PhoneCommitResult {
        PhoneCommitResult(ok: true, message: "Share a chat's photo once its upload is done\n\nThe share sheet got the photo's link before the upload finished, so the link was empty. share() now waits for the upload, and a failed share says so.")
    }
    func comment(id: Int, comments: [PhoneComment]) async throws -> PhoneOK { PhoneOK(ok: true) }
    func receipts(id: Int) async throws -> PhoneReceipts { PhoneReceipts(receipts: id == 5 ? [Self.receipt] : []) }
    func todos() async throws -> PhoneTodos { todosNow }
    func startTodo(card: String) async throws -> PhoneOK { PhoneOK(ok: true, id: 5) }
    func usage() async throws -> PhoneUsage { usageNow }
    func openPullRequest(id: Int) async throws -> PhoneOK { PhoneOK(ok: true, said: "Opened a draft pull request.") }

    /// The window's actions, as the iPad's panes use them: sample answers, nothing changes.
    func action(_ name: String, session: Int?, fields: [String: JSONValue], timeout: TimeInterval) async throws -> CodeActionResult {
        switch name {
        case "files":
            let files: [JSONValue] = Self.demoFiles.map { .string($0) }
            return CodeActionResult(["ok": true, "project_files": ["files": .array(files)]])
        case "file":
            let path = fields["path"]?.stringValue ?? ""
            return CodeActionResult(["ok": true, "file_content": ["path": .string(path), "text": .string(Self.demoFile(path))]])
        case "git":
            return CodeActionResult(["ok": true, "code_git": Self.demoGit])
        case "pr":
            return CodeActionResult(["ok": true, "code_prs": ["items": []]])
        case "commands":
            return CodeActionResult(["ok": true, "slash_list": ["items": [
                ["name": "review", "help": "Review the changes on this branch", "scope": "project"],
                ["name": "release-notes", "help": "Write release notes from the commits", "scope": "user"],
            ]]])
        case "artifact":
            return CodeActionResult(["ok": true, "artifact_content": [
                "aid": fields["aid"] ?? "demo", "version": 1, "versions": 1, "title": "Checkout mockup", "format": "html",
                "content": "<!doctype html><html><body style='font:16px -apple-system;padding:24px'><h2>Checkout</h2><p>Your cart is saved for 30 minutes.</p><button style='padding:10px 18px;border-radius:10px;border:0;background:#0a84ff;color:#fff'>Pay</button></body></html>",
            ]])
        case "bg_stop":
            let job = fields["bg"]?.stringValue ?? ""
            lock.withLock { _ = stoppedJobs.insert(job) }
            return CodeActionResult(["ok": true])
        case "commit_message":
            return CodeActionResult(["ok": true, "code_git_message": ["text": "Checkout: keep the cart when the session renews"]])
        case "lines":
            let path = fields["path"]?.stringValue ?? ""
            let start = fields["start"]?.intValue ?? 1
            let lines = Self.unchanged(path, start: start, end: fields["end"]?.intValue ?? start)
            return CodeActionResult(["ok": true, "code_lines": ["path": .string(path), "start": .int(start), "lines": .array(lines.map { .string($0) })]])
        default:
            return CodeActionResult(["ok": true, "said": "Done (demo: nothing reached a Mac)."])
        }
    }

    // The terminal: an echo with a prompt, nothing runs.
    private var demoTerm = Data("demo@mac shop % ".utf8)
    func termOpen(id: Int) async throws -> PhoneTermOpened { PhoneTermOpened(term: "demo", next: 0, folder: "shop") }
    func termRead(term: String, after: Int, wait: Int) async throws -> PhoneTermChunk {
        let all = lock.withLock { demoTerm }
        if after >= all.count, wait > 0 { try? await Task.sleep(for: .milliseconds(min(wait, 2) * 500)) }
        let now = lock.withLock { demoTerm }
        let tail = after < now.count ? now.subdata(in: after..<now.count) : Data()
        return PhoneTermChunk(data: tail.base64EncodedString(), next: now.count, dropped: false, exited: false)
    }
    func termWrite(term: String, data: String) async throws {
        lock.withLock {
            let line = data.replacingOccurrences(of: "\r", with: "\r\n")
            demoTerm.append(Data(line.utf8))
            if data.hasSuffix("\r") { demoTerm.append(Data("(demo: nothing runs)\r\ndemo@mac shop % ".utf8)) }
        }
    }
    func termResize(term: String, cols: Int, rows: Int) async throws {}
    func termClose(term: String) async throws {}

    static let demoFiles = [
        "README.md", "package.json", "src/app.ts", "src/checkout/cart.ts", "src/checkout/session.ts",
        "src/checkout/session.test.ts", "src/ui/Button.tsx", "src/ui/CartSheet.tsx",
    ]

    static func demoFile(_ path: String) -> String {
        path.hasSuffix(".md")
            ? "# Shop\n\nThe demo project Eden Code works on.\n"
            : "// \(path)\nexport function renew(session: Session) {\n  return { ...session, expiresAt: Date.now() + 30 * 60_000 }\n}\n"
    }

    static let demoGit: JSONValue = [
        "repo": true, "branch": "fix/cart-renewal", "ahead": 2, "behind": 0,
        "staged": [["code": "M", "path": "src/checkout/session.ts"]],
        "unstaged": [["code": "M", "path": "src/checkout/cart.ts"], ["code": "A", "path": "src/checkout/session.test.ts"]],
        "log": [["sha": "3f2a9c1d", "subject": "Checkout: renew the session before it expires", "author": "Eden Code"],
                ["sha": "9b81e0aa", "subject": "Cart sheet: show the saved items", "author": "Eden Code"]],
    ]
}
