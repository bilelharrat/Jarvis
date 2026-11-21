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
    /// Sessions stopped (their turn ends: done; from the Lock Screen too, where their Live
    /// Activity ends), archived (off the iPhone's list), and the ones the new-session bar
    /// started, newest first.
    private var stopped: Set<Int> = []
    private var archived: Set<Int> = []
    private var started: [PhoneSummary] = []
    private var prompts: [Int: String] = [:]
    /// When the last card was answered (the session it was for works on from then).
    private var answeredAt = Date()
    /// Words the demo's search was asked for (with -EDENCODESearchSlowCode, the first answer
    /// for each comes with its code cut short).
    private var searchedWords: Set<String> = []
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
            kept = Self.keptAtFirst
            gone = []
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

    /// Whether the demo's search is asked for these words (in this project) for the first time.
    func firstSearch(for key: String) -> Bool {
        lock.withLock { searchedWords.insert(key).inserted }
    }

    private var version: String {
        lock.withLock {
            "demo-\(answered.count)-\(sent.values.map(\.count).reduce(0, +))-\(kept.count)-\(stoppedJobs.count)-\(stopped.count)-\(archived.count)-\(started.count)-\(gone.count)"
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

    /// The demo's plans, as a Mac sends a session's to-dos: "VoiceOver labels" works through a
    /// long one, 5 of 18 done (more than three steps: it opens folded, PlanCard).
    static let plans: [Int: [PhoneView.Todo]] = [
        7: [("Read SettingsView.swift", true), ("List the buttons with no label", true),
            ("Label the Account section", true), ("Label the Models section", true),
            ("Start the VoiceOver audit", true), ("Label the Notifications section", false),
            ("Label the Appearance section", false), ("Label the Usage sheet", false),
            ("Label Pair another Mac", false), ("Label Sign out", false),
            ("Read each row’s words as one", false), ("Check the order VoiceOver reads them in", false),
            ("Run the accessibility audit in light mode", false), ("Run it again in dark mode", false),
            ("Fix what the audit finds", false), ("Check the largest text size", false),
            ("Run the unit tests", false), ("Write up what changed", false)]
            .map { PhoneView.Todo(text: $0.0, done: $0.1) },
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

    /// The demo's two Claude accounts (the Mac names an account by its email once signed in).
    static let accounts = ["you@example.com", "work@example.com"]

    /// The Usage page's numbers (mockup 08-usage-connection-a-1; every subscription's limits,
    /// build 15): $4.51 today of a $20 cap, by model. Claude on two accounts: you@example.com's
    /// 5-hour limit at 38 % resetting in 1 h 39 min (86 % in 24 min with -EDENCODEUsageNear),
    /// its weekly at 61 % until Saturday 6:00 AM; work@example.com, last heard 2 hours ago ("As
    /// of 2 h ago"), its 5-hour limit with only a status ("Under 75%"), its weekly at 24 %.
    /// Codex (one account, its windows named by their length, as Codex sends them): 5-hour
    /// at 9 %, weekly at 13 % until four days from now at 1:14 PM. Five sessions today.
    var usageNow: PhoneUsage {
        let now = Date()
        var near = false
        #if DEBUG
        near = EdenDebug.usageNear
        #endif
        let calendar = Calendar.current
        let saturday = calendar.nextDate(after: now, matching: DateComponents(hour: 6, minute: 0, weekday: 7),
                                         matchingPolicy: .nextTime) ?? now.addingTimeInterval(3 * 86_400)
        func inDays(_ days: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: days, to: now) ?? now.addingTimeInterval(Double(days) * 86_400)
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        let heard = now.addingTimeInterval(-60)
        let earlier = now.addingTimeInterval(-2 * 3600 - 4 * 60)  // (work's: its last session ended then)
        let (you, work) = (Self.accounts[0], Self.accounts[1])
        return PhoneUsage(
            today: 4.51, dayCap: 20,
            recent: (1...7).map { PhoneUsage.Day(day: "2026-10-\(9 + $0)", total: Double($0) * 0.9) },
            windows: [PhoneUsage.Window(kind: "five_hour", percent: near ? 86 : 38, status: near ? "allowed_warning" : "allowed",
                                        resetsAt: now.addingTimeInterval(near ? 24 * 60 : 99 * 60), heard: heard,
                                        account: you, macLabel: "5-hour limit", minutes: 300, asOf: heard),
                      PhoneUsage.Window(kind: "seven_day", percent: 61, resetsAt: saturday, heard: heard,
                                        account: you, macLabel: "weekly limit", minutes: 10_080, asOf: heard),
                      PhoneUsage.Window(kind: "five_hour", percent: nil, status: "allowed",
                                        resetsAt: now.addingTimeInterval(3 * 3600 + 2 * 60), heard: earlier,
                                        account: work, macLabel: "5-hour limit", minutes: 300, asOf: earlier),
                      PhoneUsage.Window(kind: "seven_day", percent: 24, resetsAt: inDays(5, 9, 0), heard: earlier,
                                        account: work, macLabel: "weekly limit", minutes: 10_080, asOf: earlier),
                      PhoneUsage.Window(kind: "primary", percent: 9, resetsAt: now.addingTimeInterval(4 * 3600 + 10 * 60),
                                        provider: "Codex", macLabel: "5-hour limit", minutes: 300,
                                        asOf: now.addingTimeInterval(-5 * 60)),
                      PhoneUsage.Window(kind: "secondary", percent: 13, resetsAt: inDays(4, 13, 14),
                                        provider: "Codex", macLabel: "weekly limit", minutes: 10_080,
                                        asOf: now.addingTimeInterval(-5 * 60))],
            byModel: [PhoneUsage.ModelCost(name: "Opus 5.5", cost: 2.20), PhoneUsage.ModelCost(name: "Sonnet 5.5", cost: 1.69),
                      PhoneUsage.ModelCost(name: "GPT-6.1 Sol", cost: 0.50), PhoneUsage.ModelCost(name: "Haiku 5", cost: 0.12)],
            // (a working one's time counts on from here: just under the minute shown, so a
            // screenshot taken soon after still says it)
            sessions: [PhoneUsage.SessionCost(id: 5, title: "Fix share-sheet crash", project: "askeden", model: "Opus 5.5",
                                              cost: 1.42, seconds: 38 * 60 - 15, working: true),
                       PhoneUsage.SessionCost(id: 11, title: "Resume after restart", model: "Model Router", cost: 1.32, seconds: 10 * 60),
                       PhoneUsage.SessionCost(id: 7, title: "VoiceOver labels", project: "askeden", model: "Opus 5.5",
                                              cost: 0.78, seconds: 21 * 60 - 15, working: true),
                       PhoneUsage.SessionCost(id: 6, title: "Passkey sign-in", project: "askeden", model: "Sonnet 5.5",
                                              cost: 0.61, seconds: 18 * 60, waiting: true),
                       PhoneUsage.SessionCost(id: 4, title: "Chat list redesign", project: "eden messenger", model: "Sonnet 5.5",
                                              cost: 0.38, seconds: 9 * 60)],
            planHeard: heard, fetched: now)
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
        if id == Self.heldID { return held(v) }
        #endif
        if let asked = lock.withLock({ prompts[id] }) {
            // Started from the list's new-task bar: what was asked, when it was asked.
            let since = lock.withLock { started.first { $0.id == id }?.updatedAt }
            v.entries = [PhoneEntry(i: 1, role: .user, text: asked, at: since)]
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
        } else if let own = Self.ownWords(id, now: now) {
            // Each of the list's other sessions says what its title says (2026-11-12: "Chat list
            // redesign" and the rest showed the share-sheet session's conversation).
            v.entries = own
        } else {
            // GChat.dc.html: a turn that fixed it (its receipt: the four files Changes shows), then the one under
            // way, running the whole suite.
            v.entries = [
                PhoneEntry(i: 1, role: .user, text: "The share sheet crashes when I share a chat with a photo. Fix it and prove it in the simulator.", at: ago(14)),
                PhoneEntry(i: 2, role: .assistant, text: "On it. I reproduced the crash: the photo goes to the share sheet before its upload finishes, so the link is empty.", at: ago(13.5)),
                PhoneEntry(i: 3, role: .tool, text: "Read share.js and ShareSheet.swift", at: ago(13)),
                PhoneEntry(i: 4, role: .tool, text: "Reproduced it in the iPhone simulator", at: ago(11)),
                PhoneEntry(i: 5, role: .tool, text: "Fixed it in 4 files", at: ago(9)),
                PhoneEntry(i: 6, role: .assistant, text: "Now it waits for the upload and falls back to the photo on the phone.", at: ago(8)),
                PhoneEntry(i: 7, role: .note, text: "Proof · Changed 4 files · tests passed (41) · risk low: small, tested change", at: ago(7.5)),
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
        v.todos = Self.plans[id] ?? []
        applyPicks(&v)
        v.next = v.entries.last?.i ?? 0
        v.v = version
        return v
    }

    /// The conversation of each session on the list that has none of the mockups' own (Passkey
    /// sign-in, Fix share-sheet crash and Resume after restart have theirs): what was asked, the
    /// steps, the reply, at the times the list says. nil for any other.
    static func ownWords(_ id: Int, now: Date) -> [PhoneEntry]? {
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        // (The list's "yesterday", less a few minutes.)
        let day = (Calendar.current.date(byAdding: .day, value: -1, to: now) ?? ago(1440)).timeIntervalSince(now) / -60
        typealias Line = (role: PhoneEntry.Role, text: String, minutes: Double)
        let lines: [Line]
        switch id {
        case 4:  // Chat list redesign: done 25 min ago, after 9 min ("Took 9 min · $0.38").
            lines = [
                (.user, "Redesign the chat list: bigger pictures, the last message on one line, unread chats in bold.", 34),
                (.assistant, "On it. I’ll change the chat row and its styles, then check it in light and dark.", 33.5),
                (.tool, "Read ChatList.swift and ChatRow.swift", 33),
                (.tool, "Rewrote the chat row", 31),
                (.tool, "Checked it in light and dark", 27),
                (.assistant, "Done. Pictures are 44 pt, the last message stays on one line and unread chats are bold. Have a look in Changes before you merge.", 25),
            ]
        case 7:  // VoiceOver labels: working, editing SettingsView.swift.
            lines = [
                (.user, "Give every button in Settings a VoiceOver label, then run the accessibility audit.", 6),
                (.assistant, "On it. I’ll go through Settings one screen at a time and run the audit as I go.", 5.5),
                (.tool, "Read SettingsView.swift", 5),
                (.tool, "Started the VoiceOver audit", 3),
                (.tool, "Editing SettingsView.swift…", 0.6),
            ]
        case 3:  // No-zoom lock for iPad: done yesterday.
            lines = [
                (.user, "Stop the page zooming in when I double-tap it on the iPad.", day + 14),
                (.assistant, "On it. The page needs a viewport rule and one style; I’ll check both in the iPad simulator.", day + 13.5),
                (.tool, "Read index.html and app.css", day + 13),
                (.tool, "Added the viewport rule", day + 10),
                (.tool, "Checked it in the iPad simulator", day + 4),
                (.assistant, "Done. A double-tap no longer zooms, and pinching to zoom still works for reading.", day),
            ]
        case 8:  // Router log cleanup: done yesterday, an hour before that.
            lines = [
                (.user, "The router’s log is too noisy. Keep errors and slow requests, drop the rest.", day + 72),
                (.assistant, "On it. I’ll filter the log in one place and count what it drops.", day + 71.5),
                (.tool, "Read router/log.py", day + 71),
                (.tool, "Changed the log filter", day + 66),
                (.tool, "12 tests passed", day + 62),
                (.assistant, "Done. The log keeps errors and requests over 2 seconds, and says how many lines it dropped each hour.", day + 60),
            ]
        case 9:  // README refresh: done 3 days ago.
            lines = [
                (.user, "Bring the README up to date: installing, the config file and the new providers.", 4330),
                (.assistant, "On it.", 4329.5),
                (.tool, "Read README.md and config.example.toml", 4329),
                (.tool, "Rewrote the install and config parts", 4324),
                (.assistant, "Done. The README covers installing, the config file and the three new providers, with an example for each.", 4320),
            ]
        case 10:  // Windows installer check: failed 6 days ago.
            lines = [
                (.user, "Check that the Windows installer still works on a clean machine.", 8660),
                (.assistant, "On it. I’ll build the installer and run it in the Windows virtual machine.", 8659.5),
                (.tool, "Built the installer", 8652),
                (.tool, "Start the Windows virtual machine (failed)", 8645),
                (.assistant, "I couldn’t finish: the Windows virtual machine didn’t start, so the installer wasn’t tried. Start it on your Mac and ask me again.", 8640),
            ]
        default:
            return nil
        }
        return lines.enumerated().map { PhoneEntry(i: $0.offset + 1, role: $0.element.role, text: $0.element.text, at: ago($0.element.minutes)) }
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

    // MARK: - A session held by the weekly stop

    /// -EDENCODEOpen session:98 (not in the demo's list): a session on "Claude account 3", which
    /// is past the weekly stop, with three messages from the phone waiting, as the owner's was on
    /// 2026-11-20. Switching account (or Automatic, while the Mac's Settings picks Claude Code's
    /// own account) sends them; switching back holds the next ones again.
    static let heldID = 98
    static let accountThree = "6a9beaf2"
    static let heldQueue = ["Also check the logout button.", "And keep me signed in for a week.", "Are you there?"]

    /// When account 3's week starts over: two to three hours on, on the hour.
    private func heldResets(_ now: Date) -> Date {
        Calendar.current.nextDate(after: now.addingTimeInterval(2 * 3600), matching: DateComponents(minute: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(3 * 3600)
    }

    func heldClaude() -> PhoneClaude {
        let (now, picked) = lock.withLock { (origin, picks[Self.heldID]?["account"]) }
        let pinned: String? = picked == nil || picked == "auto" ? nil : picked
        // (Automatic: the Mac's Settings names account 3 until the owner picks; once they have
        // picked, Automatic stands for Claude Code's own account, under the stop.)
        let account = pinned ?? (picked == "auto" ? "" : Self.accountThree)
        return PhoneClaude(pinned: pinned, account: account, accounts: [
            PhoneClaude.Account(id: "", name: Self.accounts[0], isDefault: true, weekUsed: 0.44,
                                weekResets: now.addingTimeInterval(3.6 * 86400), fiveUsed: 0.12),
            PhoneClaude.Account(id: Self.accountThree, name: Self.accounts[1], label: "Claude account 3", weekUsed: 1,
                                weekResets: heldResets(now), fiveUsed: 0, stopped: true),
        ])
    }

    private func held(_ base: PhoneView) -> PhoneView {
        var v = base
        let (now, mine) = lock.withLock { (origin, sent[Self.heldID] ?? []) }
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        v.title = "Fix the login"
        v.project = "askeden"
        v.status = .idle
        v.doing = ""
        v.background = []
        v.todos = []
        v.entries = [
            PhoneEntry(i: 1, role: .user, text: "The login page signs me out after a minute. Find out why.", at: ago(48)),
            PhoneEntry(i: 2, role: .assistant, text: "On it. I’ll read the session code and reproduce it first.", at: ago(47.5)),
            PhoneEntry(i: 3, role: .tool, text: "Read auth.ts and session.ts", at: ago(47)),
            PhoneEntry(i: 4, role: .tool, text: "Reproduced it in the browser", at: ago(44)),
            PhoneEntry(i: 5, role: .assistant, text: "Found it: the session cookie is set to expire after 60 seconds instead of 60 minutes. Want me to fix it?", at: ago(42)),
        ]
        let claude = heldClaude()
        v.claude = claude
        let typed = mine.filter { $0.role == .user }.map(\.text)
        let waiting = Self.heldQueue + typed
        if claude.account == Self.accountThree {
            v.queue = waiting.enumerated().map { PhoneView.Queued(id: "\($0.offset + 1)", text: $0.element) }
            v.queued = waiting.count
            let resets = claude.named(Self.accountThree)?.weekResets
            v.hold = PhoneHold(why: "Stopped: \(Self.accounts[1]) is at 100% of its week (the stop is 85%). Settings › Models changes the stop.",
                               kind: PhoneHold.claudeAccount, account: Self.accountThree, until: resets, waiting: waiting.count)
        } else {
            // Gone in on the other account, one after the other, and answered.
            var next = 6
            for text in waiting {
                v.entries.append(PhoneEntry(i: next, role: .user, text: text, at: now))
                next += 1
            }
            v.entries.append(PhoneEntry(i: next, role: .assistant, text: Self.demoReply, at: now))
        }
        applyPicks(&v)
        v.next = v.entries.last?.i ?? 0
        v.v = version
        return v
    }

    func setAccount(id: Int, account: String?) async throws -> PhoneAccountReply {
        pick("account", account ?? "auto", session: id)
        let claude = heldClaude()
        let name = claude.named(claude.account)?.name ?? AccountText.ownAccount
        let said = account == nil ? "This session's Claude account is automatic again: \(name) for now." : "This session now runs on \(name)."
        #if DEBUG
        let hold = id == Self.heldID ? view(id).hold : nil
        #else
        let hold: PhoneHold? = nil
        #endif
        return PhoneAccountReply(ok: true, said: said, claude: claude, hold: hold)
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
    ], cost: 0.38, seconds: 372, added: 60, removed: 6, after: 6, model: "Claude Opus 5.5")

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
    func send(id: Int, text: String, pictures: [CodeAttachment], files: [String]) async throws -> PhoneOK {
        try await send(id: id, text: Self.withFiles(text, files))
    }

    /// The demo takes a piece in a moment and keeps nothing: the last one answers a made-up
    /// path in the Mac's upload folder.
    func upload(name: String, size: Int, offset: Int, piece: Data, upload: String?) async throws -> UploadReply {
        try await Task.sleep(for: .milliseconds(120))
        let have = offset + piece.count
        if have >= size { return .done(path: "~/Documents/Eden Code/From iPhone/\(name)", name: name) }
        return .took(upload: upload ?? UUID().uuidString, have: have)
    }

    /// A line on top for each file, as the Mac writes them (big_files.with_note).
    static func withFiles(_ text: String, _ files: [String]) -> String {
        let lines = files.map { "Attached: \(URL(fileURLWithPath: $0).lastPathComponent)" }
        return (lines + [text]).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n")
    }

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

    /// The Lock Screen's mockup (07-live-activity-b-1): Passkey sign-in asks to run the
    /// migration, two sessions run their tests, Chat list redesign is done with its receipt.
    func liveStates(ids: [Int]) async throws -> [String: PhoneLiveState] {
        let (now, done, halted) = lock.withLock { (Date(), answered, stopped) }
        let stamp = now.timeIntervalSince1970
        typealias State = JarvisActivityAttributes.ContentState
        func working(_ title: String, done count: Int, of total: Int, ago: Double, cost: Double) -> State {
            State(title: "Eden Code · askeden", status: "Working", detail: "Running a command", progress: Double(count) / Double(total),
                  updatedAt: stamp, startedAt: stamp - ago, done: count, total: total, model: "Opus 5.5", cost: cost,
                  words: .init(title: title, step: "Running tests"))
        }
        var all: [Int: PhoneLiveState] = [
            5: PhoneLiveState(state: working("Fix share-sheet crash", done: 31, of: 41, ago: 134, cost: 1.42)),
            7: PhoneLiveState(state: working("VoiceOver labels", done: 4, of: 13, ago: 70, cost: 0.78)),
            4: PhoneLiveState(state: State(title: "Eden Code · eden messenger", status: "Done", updatedAt: stamp, model: "Sonnet 5.5",
                                           receipt: .init(outcome: "done", tests: "18 tests passed", files: 3, seconds: 540, cost: 0.38,
                                                          at: stamp - 25 * 60),
                                           words: .init(title: "Chat list redesign")), ended: true),
        ]
        let card = Self.migrationCard
        if done.contains(card.id) {
            all[6] = PhoneLiveState(state: working("Passkey sign-in", done: 2, of: 6, ago: 20, cost: 0.61))
        } else {
            all[6] = PhoneLiveState(state: State(
                title: "Eden Code · askeden", status: "Needs you", detail: "Waiting for you", needsYou: true, updatedAt: stamp,
                startedAt: stamp - 300, model: "Sonnet 5.5", cost: 0.61,
                ask: .init(id: card.id, line: "Can I run a command?", allow: "allow", deny: "deny", faceID: true),
                words: .init(title: "Passkey sign-in", question: card.approval.question, command: card.approval.detail)))
        }
        for id in halted where all[id] != nil && all[id]?.ended == false {
            all[id] = PhoneLiveState(state: State(title: "Eden Code · askeden", status: "Done", updatedAt: stamp,
                                                  receipt: .init(outcome: "stopped", files: 0, seconds: 140, cost: all[id]?.state.cost ?? 0, at: stamp),
                                                  words: all[id]?.state.words), ended: true)
        }
        return Dictionary(uniqueKeysWithValues: ids.compactMap { id in all[id].map { ("code:\(id)", $0) } })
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

    func newSession(directory: String, prompt: String, mode: String, model: String?, isolated: Bool?, effort: String?, files: [String]) async throws -> PhoneOK {
        try await newSession(directory: directory, prompt: Self.withFiles(prompt, files), mode: mode, model: model, isolated: isolated, effort: effort)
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
