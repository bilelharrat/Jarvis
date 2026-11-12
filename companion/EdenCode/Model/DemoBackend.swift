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
    private var kept: Set<String> = ["h3"]
    /// Cards answered in the demo (they leave the Inbox and their session moves on).
    private var answered: Set<String> = []
    /// What the owner typed into each demo session, with the demo's reply.
    private var sent: [Int: [PhoneEntry]] = [:]
    /// Background jobs stopped in the demo (they leave the line above the input bar).
    private var stoppedJobs: Set<String> = []
    /// Sessions stopped (their turn ends: done), archived (off the iPhone's list), and the ones
    /// the new-session bar started, newest first.
    private var stopped: Set<Int> = []
    private var archived: Set<Int> = []
    private var started: [PhoneSummary] = []
    private var prompts: [Int: String] = [:]
    /// When the last card was answered (the session it was for works on from then).
    private var answeredAt = Date()
    /// The model, effort and mode picked in a session's sheet (the input box's label), by
    /// session: "model" (a ref), "effort", "mode".
    private var picks: [Int: [String: String]] = [:]
    /// When this demo began: its sessions' times count back from then, so the home view it
    /// answers stays the same from one poll to the next until something in it changes, as a
    /// Mac's does (counted from each poll, the demo redrew the session screen every 5 s).
    private var origin = Date()

    /// The demo's projects (the one renamed from the owner's own: DESIGN.md never shows it).
    static let thirdProject = "model router"

    /// Back to the sample state (each "Try a demo" starts fresh).
    func reset() {
        lock.withLock {
            kept = ["h3"]
            answered = []
            sent = [:]
            stoppedJobs = []
            stopped = []
            archived = []
            started = []
            prompts = [:]
            picks = [:]
            answeredAt = Date()
            origin = Date()
        }
    }

    private var version: String {
        lock.withLock {
            "demo-\(answered.count)-\(sent.values.map(\.count).reduce(0, +))-\(kept.count)-\(stoppedJobs.count)-\(stopped.count)-\(archived.count)-\(started.count)"
                + (picks.isEmpty ? "" : "-" + picks.keys.sorted().map { id in
                    (picks[id] ?? [:]).sorted { $0.key < $1.key }.map { "\(id)\($0.key)=\($0.value)" }.joined(separator: ",")
                }.joined(separator: ";"))
        }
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

    /// The G mockups' sessions (GDrawer.dc.html, and the iPhone redesign's 01-home): one waits
    /// on the owner, two work (each with its step and its time), the rest are done today,
    /// yesterday and earlier. Sessions started from the new-session bar come first.
    var homeNow: PhoneHome {
        let (now, done, stoppedNow, archivedNow, startedNow, answeredNow) = lock.withLock {
            (origin, answered, stopped, archived, started, answeredAt)
        }
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? ago(1440)
        let waiting = [Self.migrationCard, Self.questionCard].filter { !done.contains($0.id) }
        let third = Self.thirdProject
        let sessions = startedNow + [
            PhoneSummary(id: 5, title: "Fix share-sheet crash", project: "askeden", status: .working, mode: "ask",
                         modeLabel: "Manual", model: "Opus 5.5", costUSD: 1.42, updatedAt: ago(2),
                         step: "Running tests · 3 of 41", stepSince: now.addingTimeInterval(-102)),
            PhoneSummary(id: 6, title: "Passkey sign-in", project: "askeden", status: waiting.isEmpty ? .working : .needsYou, mode: "edits",
                         modeLabel: "Accept edits", model: "Sonnet 5.5", costUSD: 0.61, updatedAt: ago(9),
                         step: waiting.isEmpty ? "Writing the passkeys table" : "", stepSince: waiting.isEmpty ? answeredNow : nil),
            PhoneSummary(id: 4, title: "Chat list redesign", project: "eden messenger", status: .done, model: "Sonnet 5.5", costUSD: 0.38, updatedAt: ago(25)),
            // A long one at rest (the owner's TestFlight 2 screenshots): it scrolls under the
            // header and must end above the input bar; the drawer says "Resting", not "Waiting".
            PhoneSummary(id: 11, title: "Resume after restart", project: third, status: .resting, model: "Model Router",
                         costUSD: 0.84, updatedAt: ago(70)),
            PhoneSummary(id: 7, title: "VoiceOver labels", project: "askeden", status: .working, model: "Opus 5.5", costUSD: 0.20, updatedAt: ago(40),
                         step: "Editing SettingsView.swift", stepSince: now.addingTimeInterval(-38)),
            PhoneSummary(id: 3, title: "No-zoom lock for iPad", project: "askeden", status: .done, model: "Sonnet 5.5", costUSD: 0.52, updatedAt: yesterday),
            PhoneSummary(id: 8, title: "Router log cleanup", project: third, status: .done, model: "Haiku 5", costUSD: 0.09, updatedAt: yesterday.addingTimeInterval(-3600)),
            PhoneSummary(id: 9, title: "README refresh", project: third, status: .done, model: "Haiku 5", costUSD: 0.05, updatedAt: ago(60 * 24 * 3)),
            PhoneSummary(id: 10, title: "Windows installer check", project: third, status: .failed, model: "Opus 5.5", costUSD: 2.10, updatedAt: ago(60 * 24 * 6)),
        ]
        return PhoneHome(
            sessions: sessions.map { session in
                var session = session
                if stoppedNow.contains(session.id) && session.status == .working {
                    session.status = .done
                    session.step = ""
                    session.stepSince = nil
                }
                session.archived = archivedNow.contains(session.id)
                return session
            },
            attention: waiting,
            pinned: nil,
            exterminator: []
        )
    }

    static let migrationCard = PhoneCard(
        approval: Approval(id: "c-migrate", question: "Can I add the passkeys table?",
                           detail: "wrangler d1 migrations apply eden --remote",
                           choices: [ApprovalChoice(id: "allow", label: "Allow"),
                                     ApprovalChoice(id: "always", label: "Yes, and don't ask again for wrangler d1 commands in askeden"),
                                     ApprovalChoice(id: "deny", label: "Deny")],
                           source: .code, taskID: 6),
        faceID: true, tool: "Bash", summary: "Run a database migration")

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
                       PhoneOptions.Project(name: Self.thirdProject, branch: "log-cleanup", running: 0)],
            defaultModel: "claude:opus",
            efforts: CodeEfforts.all,
            defaultEffort: "medium")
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
        // (Its model by the list's short name: "Sonnet 5.5" is Claude Sonnet 5.5's row.)
        let named = summary?.model ?? "Opus 5.5"
        let row = optionsNow.models.first { !$0.router && ($0.name == named || $0.name.hasSuffix(" " + named)) }
        v.model = row?.ref ?? "claude:opus"
        v.modelLabel = row?.name ?? named
        v.effort = "medium"
        v.doing = v.status == .working ? (summary?.step.isEmpty == false ? summary?.step ?? "" : "Running tests · 3 of 41") : ""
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
        if let asked = lock.withLock({ prompts[id] }) {
            v.entries = [PhoneEntry(i: 1, role: .user, text: asked)]
            v.entries += lock.withLock { sent[id] ?? [] }
            applyPicks(&v)
            v.next = v.entries.last?.i ?? 0
            v.v = version
            return v
        }
        let now = lock.withLock { origin }
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        if id == 11 {
            v.model = "router"
            v.modelLabel = "Model Router"
            v.router = true
            v.routedLabel = "Claude Sonnet 5.5"
            v.entries = Self.restartTranscript(now: now)
            #if DEBUG
            if EdenDebug.liveTurn {
                // -EDENCODELiveTurn YES: its second turn is still under way (the redesign's
                // 03-session-a-3: "Working 1 min · Restarting Eden Code").
                v.status = .working
                v.doing = "Restarting Eden Code"
                v.entries = Array(v.entries.prefix { $0.i < 16 }) + [
                    PhoneEntry(i: 16, role: .user, text: "And after a restart?", at: now.addingTimeInterval(-75)),
                    PhoneEntry(i: 17, role: .tool, text: "Restarting Eden Code", at: now.addingTimeInterval(-62)),
                ]
            }
            #endif
        } else if id == 6 {
            // GAsk.dc.html, as the redesign's 04-approval-a draws it.
            v.entries = [
                PhoneEntry(i: 1, role: .user, text: "Add passkey sign-in to the site. Keep email links as the fallback.", at: ago(14)),
                PhoneEntry(i: 2, role: .assistant, text: "On it. Passkeys need a sign-in flow, two endpoints and one table. I’ll write and test the code first, then ask before I touch the database.", at: ago(13.5)),
                PhoneEntry(i: 3, role: .tool, text: "Read auth.ts and sign-in.js", at: ago(13)),
                PhoneEntry(i: 4, role: .tool, text: "Wrote the sign-in flow", at: ago(12)),
                PhoneEntry(i: 5, role: .tool, text: "Wrote migration 0042_passkeys.sql", at: ago(11)),
                PhoneEntry(i: 6, role: .tool, text: "24 tests passed", at: ago(10)),
                PhoneEntry(i: 7, role: .assistant, text: "Done with the code. The last step is the database: I need to add one table for passkeys.", at: ago(9)),
            ]
        } else {
            // GChat.dc.html: a turn that fixed it (its receipt: two files), then the one under
            // way, running the whole suite.
            v.entries = [
                PhoneEntry(i: 1, role: .user, text: "The share sheet crashes when I share a chat with a photo. Fix it and prove it in the simulator.", at: ago(14)),
                PhoneEntry(i: 2, role: .assistant, text: "On it. I reproduced the crash: the photo goes to the share sheet before its upload finishes, so the link is empty.", at: ago(13.5)),
                PhoneEntry(i: 3, role: .tool, text: "Read share.js and ShareSheet.swift", at: ago(13)),
                PhoneEntry(i: 4, role: .tool, text: "Reproduced it in the iPhone simulator", at: ago(11)),
                PhoneEntry(i: 5, role: .tool, text: "Fixed it in 2 files", at: ago(9)),
                PhoneEntry(i: 6, role: .assistant, text: "Now it waits for the upload and falls back to the photo on the phone.", at: ago(8)),
                PhoneEntry(i: 7, role: .note, text: "Proof · Changed 2 files · tests passed (41) · risk low: small, tested change", at: ago(7.5)),
            ]
            if v.status == .working {
                v.entries += [
                    PhoneEntry(i: 8, role: .user, text: "Run the whole suite before you finish.", at: ago(2)),
                    PhoneEntry(i: 9, role: .tool, text: "Running tests · 3 of 41…", at: ago(1.5)),
                ]
            }
        }
        v.cards = homeNow.attention.filter { $0.taskID == id }
        v.entries += lock.withLock { sent[id] ?? [] }
        let stopped = lock.withLock { stoppedJobs }
        v.background = (Self.jobs[id] ?? []).filter { !stopped.contains($0.id) }
        applyPicks(&v)
        v.next = v.entries.last?.i ?? 0
        v.v = version
        return v
    }

    /// What was picked in the session's sheet (model, effort, mode), over what the demo says.
    private func applyPicks(_ v: inout PhoneView) {
        let id = v.id
        guard let picked = lock.withLock({ picks[id] }) else { return }
        if let ref = picked["model"], let row = optionsNow.models.first(where: { $0.ref == ref }) {
            v.model = row.ref
            v.modelLabel = row.name
            v.router = row.router
            v.routedLabel = row.router ? "Claude Sonnet 5.5" : ""
        }
        if let effort = picked["effort"] { v.effort = effort }
        if let mode = picked["mode"] {
            v.mode = mode
            v.modeLabel = CodeModes.name(mode)
        }
    }

    private func pick(_ key: String, _ value: String, session id: Int) {
        lock.withLock { picks[id, default: [:]][key] = value }
    }

    /// "Resume after restart", as the redesign's mockups draw it (03-session-a): a turn of 12
    /// steps (one failed and put right) with a receipt for 4 files, then a short one. Its steps
    /// are worded as a Mac words them as they start ("Reading TODO.md", tasks.describe_tool);
    /// the iPhone's work list says them done ("Read TODO.md").
    static func restartTranscript(now: Date) -> [PhoneEntry] {
        func at(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let steps = ["Reading TODO.md", "Reading ROADMAP.md", "Running the installer check on Windows", "Editing PairingSheet.swift",
                     "Scanning a QR code in the simulator", "Running the tests: 41 passed",
                     "Running the tests: 2 failed (failed)\nAssertionError: the server wasn’t up yet",
                     "Making 2 tests wait for the server", "Running the tests: 42 passed", "Editing ReceiptsView.swift",
                     "Running the tests: 43 passed", "Ticking 4 items in TODO.md"]
        var out = [PhoneEntry(i: 1, role: .user, text: "Pick up where we left off before the restart.", at: at(84))]
        for (n, step) in steps.enumerated() {
            out.append(PhoneEntry(i: 2 + n, role: .tool, text: step, at: at(83.5 - Double(n) * 0.7)))
        }
        out += [
            PhoneEntry(i: 14, role: .assistant, text: "All four are done: the Windows installer check passes, the pairing sheet scans the QR code, two flaky tests wait for the server, and receipts load the last five turns.", at: at(74.9)),
            PhoneEntry(i: 15, role: .note, text: "Proof · Changed 4 files · tests passed (43) · risk low: small, tested change", at: at(74.5)),
            PhoneEntry(i: 16, role: .user, text: "And after a restart?", at: at(72.2)),
            PhoneEntry(i: 17, role: .tool, text: "Restarting Eden Code", at: at(72)),
            PhoneEntry(i: 18, role: .tool, text: "Reopening the session", at: at(71.6)),
            PhoneEntry(i: 19, role: .tool, text: "Running the restart test: passed", at: at(71.3)),
            PhoneEntry(i: 20, role: .assistant, text: "Back after the restart: it picks up where it left off, with the same session, the same model and the queue as it was.", at: at(71)),
            PhoneEntry(i: 21, role: .note, text: "Proof · Changed 0 files · tests passed (1) · risk low: small, tested change", at: at(70.5)),
        ]
        return out
    }

    /// Its receipts (code_receipts), as the Mac's receipts?tail sends them.
    static let restartReceipts = [
        PhoneReceipt(i: 15, text: "Proof · Changed 4 files · tests passed (43)", risk: "low", why: "small, tested change", fileCount: 4,
                     rows: [.init(mark: .good, text: "43 tests passed"), .init(mark: .good, text: "Security scan clean")],
                     cost: 1.19, seconds: 552, added: 42, removed: 7, after: 14),
        PhoneReceipt(i: 21, text: "Proof · Restart test passed", risk: "low", why: "small, tested change", fileCount: 0,
                     rows: [.init(mark: .good, text: "Restart test passed")], cost: 0.13, seconds: 72, after: 20),
    ]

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

    var changesNow: PhoneChanges {
        lock.withLock {
            PhoneChanges(id: 5, files: [
                PhoneChanges.File(path: "web/chat/share.js", added: 14, removed: 3, hunks: [
                    PhoneChanges.Hunk(id: "h1", n: 1, newStart: 41, oldStart: 41, header: "async function share()", lines: PhoneChanges.Line.number([
                        ["-", "const url = chat.image?.remoteUrl;"],
                        ["+", "const img = await chat.image?.uploaded();"],
                        ["+", "const url = img?.remoteUrl ?? img?.localFile;"],
                    ], oldStart: 41, newStart: 41), kept: kept.contains("h1")),
                ]),
                PhoneChanges.File(path: "ios/ShareSheet.swift", added: 6, removed: 1, hunks: [
                    PhoneChanges.Hunk(id: "h3", n: 2, newStart: 12, oldStart: 12, lines: PhoneChanges.Line.number([
                        ["+", "guard let url else { return shareText() }"],
                    ], oldStart: 12, newStart: 12), kept: kept.contains("h3")),
                ]),
            ])
        }
    }

    static let receipt = PhoneReceipt(i: 7, text: "Proof · Changed 2 files · tests passed (41)", risk: "low", why: "small, tested change", fileCount: 2, rows: [
        .init(mark: .good, text: "41 tests passed"), .init(mark: .good, text: "7 of 9 mutants caught"),
        .init(mark: .good, text: "Security scan clean"), .init(mark: .good, text: "Checked in simulator"),
        .init(mark: .warn, text: "1 assumption"), .init(mark: .good, text: "Guardrails held"),
    ], cost: 0.84, seconds: 372, added: 20, removed: 4, after: 6)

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
    func stop(id: Int) async throws -> PhoneOK {
        lock.withLock { _ = stopped.insert(id) }
        return PhoneOK(ok: true)
    }
    func answer(card: String, choice: String, feedback: String?) async throws -> PhoneOK {
        lock.withLock {
            if answered.insert(card).inserted { answeredAt = Date() }
        }
        return PhoneOK(ok: true)
    }
    func setMode(id: Int, mode: String) async throws -> PhoneOK {
        pick("mode", mode, session: id)
        return PhoneOK(ok: true)
    }
    func setModel(id: Int, ref: String) async throws -> PhoneOK {
        pick("model", ref, session: id)
        return PhoneOK(ok: true)
    }
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?) async throws -> PhoneOK {
        try await newSession(directory: directory, prompt: prompt, mode: mode, model: model, isolated: isolated, effort: nil)
    }

    /// A new session at the top of Working, as a Mac's list has it: titled by what was asked
    /// (a Mac names it a moment later), on its first step. Nothing runs.
    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?) async throws -> PhoneOK {
        let now = Date()
        let title = prompt.split(whereSeparator: \.isNewline).first.map { String($0.prefix(120)) } ?? prompt
        let made = lock.withLock { () -> PhoneSummary in
            let id = 12 + started.count
            let session = PhoneSummary(id: id, title: title, project: directory, status: .working, mode: mode, modeLabel: CodeModes.name(mode),
                                       model: "Opus 5.5", updatedAt: now, step: "Starting", stepSince: now)
            started.insert(session, at: 0)
            prompts[id] = prompt
            return session
        }
        return PhoneOK(ok: true, id: made.id)
    }

    func archive(id: Int, archived: Bool) async throws -> PhoneOK {
        lock.withLock {
            if archived { self.archived.insert(id) } else { self.archived.remove(id) }
        }
        return PhoneOK(ok: true)
    }
    func land(id: Int) async throws -> PhoneOK { PhoneOK(ok: true, said: "Confirm on its card.") }
    func discard(id: Int) async throws -> PhoneOK { PhoneOK(ok: true, said: "Confirm on its card.") }
    func unpin() async throws -> PhoneOK { PhoneOK(ok: true) }
    func changes(id: Int, view: String) async throws -> PhoneChanges { changesNow }
    func hunk(id: Int, hunks: [String], action: String, view: String) async throws -> PhoneHunkResult {
        lock.withLock {
            for hunk in hunks {
                if action == "keep" { kept.insert(hunk) } else { kept.remove(hunk) }
            }
        }
        let data = try JSONEncoder().encode(["ok": true])
        var result = try JSONDecoder().decode(PhoneHunkResult.self, from: data)
        result.changes = changesNow
        return result
    }
    func comment(id: Int, comments: [PhoneComment]) async throws -> PhoneOK { PhoneOK(ok: true) }
    func receipts(id: Int) async throws -> PhoneReceipts {
        PhoneReceipts(receipts: id == 5 ? [Self.receipt] : id == 11 ? Self.restartReceipts : [])
    }
    func todos() async throws -> PhoneTodos { todosNow }
    func startTodo(card: String) async throws -> PhoneOK { PhoneOK(ok: true, id: 5) }
    func usage() async throws -> PhoneUsage { usageNow }
    func openPullRequest(id: Int) async throws -> PhoneOK { PhoneOK(ok: true, said: "Opened a draft pull request.") }

    /// The window's actions, as the iPad's panes use them: sample answers, nothing changes.
    func action(_ name: String, session: Int?, fields: [String: JSONValue], timeout: TimeInterval) async throws -> CodeActionResult {
        // The input box's sheet: an effort, Plan or Bypass (the window's own effort and mode).
        if ["effort", "mode"].contains(name), let session, let value = fields[name]?.stringValue {
            pick(name, value, session: session)
            return CodeActionResult(["ok": true])
        }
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
