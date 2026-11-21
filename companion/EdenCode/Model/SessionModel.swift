import Foundation
import Observation

/// One session on screen: the long poll in a Task while it shows (docs/eden-code-phone.md:
/// after/seen/v, at most 25 s a wait; back off 1, 2, 4 … 30 s on errors), the entries keyed
/// by i with `changed` replacing in place, the streamed words, and what the composer does.
@MainActor
@Observable
final class SessionModel {
    let id: Int
    /// What the screen shows of the session (its title, status, mode, cards…). The long poll's
    /// place (cursor) and the streamed words (live) are kept apart from it, so an answer that
    /// only moves those (every streamed word changes v) redraws only what shows them.
    private(set) var view: PhoneView
    /// Where the long poll is (docs/eden-code-phone.md: after, seen, v).
    struct Cursor: Equatable {
        var next = 0
        var seen = 0
        var v = ""
    }
    @ObservationIgnored private(set) var cursor = Cursor()
    /// The words of the reply streaming in now (the live bubble), as it's drawn: at most once
    /// every liveEvery, however fast the Mac's answers come (a Mac on the same Wi-Fi answers
    /// for every few words; each answer redrew the bubble, 2026-11-11).
    private(set) var live = ""
    /// The newest streamed words, not drawn yet (live has them once liveEvery is up).
    @ObservationIgnored private var liveComing = ""
    @ObservationIgnored private var liveDrawn: ContinuousClock.Instant?
    @ObservationIgnored private var liveDue: Task<Void, Never>?
    /// The streamed words are drawn at most this often (about 20 times a second).
    static var liveEvery: Duration = .milliseconds(50)
    /// Every entry so far, in order (new ones appended, changed ones replaced).
    private(set) var entries: [PhoneEntry] = []
    /// The entries as rows (Row), worked out once when the entries change, not on every
    /// redraw of the screen (a long session has thousands).
    private(set) var rows: [Row] = []
    /// What the transcript draws: the rows less the step running now (visibleRows).
    private(set) var shownRows: [Row] = []
    /// The iPhone's chat (ChatRow: each turn's work folded into one line), worked out with
    /// the rows, and again when the receipts come or the session starts or stops working.
    private(set) var chatRows: [ChatRow] = []
    /// The rows as the screen holds them: each in a box that stays the same while its row does
    /// (Kept), so a new entry draws its own row, not every row on screen again.
    private(set) var shownKept: [Kept<Row>] = []
    private(set) var chatKept: [Kept<ChatRow>] = []
    private(set) var receipts: [PhoneReceipt] = [] {
        didSet { if receipts != oldValue { showChat() } }
    }
    /// The first entry this phone holds while older ones are still on the Mac (the session
    /// opened on its newest: code_phone.view's tail); 0 when it has them all, or the Mac sent
    /// them all from the first (an older Mac).
    private(set) var olderBefore = 0
    private(set) var loadingOlder = false
    /// The first answer is in: entries after it arrive live (the screen follows them).
    private(set) var loaded = false
    var problem: String?
    var said: String?
    var sending = false
    private(set) var gone = false

    /// Entries asked for at once: the newest on opening, then each older page.
    static let page = 100
    /// The most entries held: past it, a session watched for hours keeps its newest `keep`
    /// (older ones come back a page at a time, as when it opened on its newest). Only with a Mac
    /// that reads back by page.
    static var most = 3_000
    static var keep = 2_000
    /// The Mac reads back by page (its answers say `before`): entries let go of can come back.
    @ObservationIgnored private var macPages = false
    /// A receipts fetch that failed is tried again (2, 4, 8 … s), a few times.
    static var receiptsBackoff: Duration = .seconds(2)
    @ObservationIgnored private var receiptsTries = 0
    @ObservationIgnored private var receiptsRetry: Task<Void, Never>?

    private let backend: any CodeBackend
    private var loop: Task<Void, Never>?
    /// Where each entry is in entries, by its i.
    @ObservationIgnored private var index: [Int: Int] = [:]

    init(id: Int, backend: any CodeBackend) {
        self.id = id
        self.backend = backend
        view = PhoneView(id: id)
    }

    var working: Bool { view.status == .working }
    var title: String { view.title.isEmpty ? "Session \(id)" : view.title }

    /// Applies one answer of the long poll. The entries (and so the transcript) change only
    /// when something in them did: an answer with nothing new (a wait that timed out, a
    /// streamed word) leaves them alone.
    func apply(_ next: PhoneView) {
        if next.before != nil { macPages = true }
        var list = entries
        var touched = false
        var inOrder = true
        var added = false
        for entry in next.entries {
            if let at = index[entry.i] {
                if list[at] != entry { list[at] = entry; touched = true }
            } else {
                if let last = list.last, entry.i < last.i { inOrder = false }
                index[entry.i] = list.count
                list.append(entry)
                touched = true
                added = true
            }
        }
        for entry in next.changed {
            if let at = index[entry.i], list[at] != entry { list[at] = entry; touched = true }
        }
        let wasWorking = working
        cursor = Cursor(next: next.next, seen: next.seen, v: next.v)
        takeLive(next.live)
        var kept = next
        kept.entries = []
        kept.changed = []
        kept.before = nil
        kept.next = 0
        kept.seen = 0
        kept.v = ""
        kept.live = ""
        if kept != view { view = kept }
        // A job that ended is no longer stopping.
        if !stoppingJobs.isEmpty {
            let running = Set(kept.background.map(\.id))
            let still = stoppingJobs.intersection(running)
            if still != stoppingJobs { stoppingJobs = still }
        }
        if touched {
            if !inOrder { list.sort { $0.i < $1.i } }
            // (Hours of a session: the newest kept, the rest a page at a time when read back.)
            if added && macPages && list.count > Self.most {
                list.removeFirst(list.count - Self.keep)
                olderBefore = list.first?.i ?? 0
                set(list, reindex: true)
            } else {
                set(list, reindex: !inOrder)
            }
        } else if wasWorking != working {
            showRows()
        }
    }

    /// An older page (read back to the top): its entries go before the ones held.
    func prepend(_ older: [PhoneEntry]) {
        let new = older.filter { index[$0.i] == nil }
        guard !new.isEmpty else { return }
        set((new + entries).sorted { $0.i < $1.i }, reindex: true)
    }

    private func set(_ list: [PhoneEntry], reindex: Bool) {
        entries = list
        if reindex {
            index = Dictionary(list.enumerated().map { ($1.i, $0) }, uniquingKeysWith: { _, last in last })
        }
        rows = Self.rows(list)
        showRows()
        askForNewReceipts()
    }

    private func showRows() {
        let shown = Self.visibleRows(rows, working: working)
        if shown != shownRows {
            shownRows = shown
            shownKept = Kept.keep(shown, from: shownKept)
        }
        showChat()
    }

    private func showChat() {
        let chat = Self.chat(entries, receipts: receipts, working: working)
        if chat != chatRows {
            chatRows = chat
            chatKept = Kept.keep(chat, from: chatKept)
        }
    }

    /// A receipt's entry newer than the receipts fetched (it's written once the turn's checks
    /// are in, up to minutes after the turn): they're fetched again, once for it, so its line
    /// has its cost and its chip its counts. (One older than those fetched is past the Mac's
    /// tail: read from its words, never fetched for.)
    @ObservationIgnored private var receiptsAskedFor: Set<Int> = []
    @ObservationIgnored private(set) var receiptsFetched = false
    private func askForNewReceipts() {
        guard receiptsFetched else { return }  // (the first fetch is on its way: start())
        let newest = receipts.map(\.i).max() ?? 0
        let new = entries.suffix(40).filter {
            $0.i > newest && $0.role == .note && $0.text.hasPrefix("Proof · ") && !receiptsAskedFor.contains($0.i)
        }
        guard !new.isEmpty else { return }
        receiptsAskedFor.formUnion(new.map(\.i))
        Task { await loadReceipts() }
    }

    // MARK: - The streamed words, drawn at most every liveEvery

    /// The newest streamed words: drawn now if they haven't been for liveEvery, else once it's
    /// up (the newest then). Words gone (the reply's entry came) go at once, so the reply is
    /// never on screen twice.
    private func takeLive(_ words: String) {
        guard words != liveComing || words != live else { return }
        liveComing = words
        if words.isEmpty {
            showLive()
            return
        }
        if let drawn = liveDrawn {
            let since = ContinuousClock.now - drawn
            if since < Self.liveEvery {
                guard liveDue == nil else { return }  // (the one waiting draws the newest)
                let wait = Self.liveEvery - since
                liveDue = Task { [weak self] in
                    try? await Task.sleep(for: wait)
                    guard !Task.isCancelled else { return }
                    self?.showLive()
                }
                return
            }
        }
        showLive()
    }

    /// Draws the newest streamed words now.
    func showLive() {
        liveDue?.cancel()
        liveDue = nil
        liveDrawn = .now
        if live != liveComing { live = liveComing }
    }

    /// The screens watching it now. The store keeps the model, so two screens can share it for
    /// a moment: SwiftUI shows the new one (a new text size, the iPad's layout changing) before
    /// the old one goes, and the old one going mustn't stop the new one's long poll.
    @ObservationIgnored private var watchers = 0
    /// The long poll is running.
    var watching: Bool { loop != nil }

    func start() {
        watchers += 1
        guard loop == nil else { return }
        loop = Task { [weak self] in await self?.run() }
        Task { await loadReceipts() }
    }

    /// A screen stops watching (each start() has one); the long poll stops with the last.
    func stopWatching() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        loop?.cancel()
        loop = nil
    }

    /// Stops the long poll whoever watches (the store forgets the model: another Mac, or
    /// too many kept).
    func forget() {
        watchers = 0
        loop?.cancel()
        loop = nil
        receiptsRetry?.cancel()
        receiptsRetry = nil
    }

    /// The page older than the first entry held (the owner read back to the top).
    func loadOlder() async {
        if let page = await fetchOlder() { takeOlder(page) }
    }

    /// Asks the Mac for the page older than the first entry held, without putting it in yet
    /// (the screen puts it in once the list is still: takeOlder). nil when there's none, or
    /// it didn't come (reaching the top again asks again).
    func fetchOlder() async -> PhoneView? {
        guard olderBefore > 0, !loadingOlder else { return nil }
        loadingOlder = true
        defer { loadingOlder = false }
        return try? await backend.session(id: id, after: cursor.next, seen: cursor.seen, v: cursor.v, wait: 0,
                                          tail: Self.page, before: olderBefore)
    }

    /// Puts an older page in, before the entries held.
    func takeOlder(_ page: PhoneView) {
        prepend(page.entries)
        olderBefore = page.before ?? 0
    }

    private func run() async {
        var backoff = 1.0
        var first = true
        while !Task.isCancelled {
            do {
                // A session this phone has nothing of opens on its newest entries (one round
                // trip, not one per 200 from the first); one it holds carries on from there.
                let fresh = entries.isEmpty && cursor.next == 0
                let next = try await backend.session(id: id, after: cursor.next, seen: cursor.seen, v: first ? "" : cursor.v,
                                                     wait: first ? 0 : 25, tail: fresh ? Self.page : 0, before: 0)
                let finished = view.status == .working && next.status != .working
                if fresh, let before = next.before { olderBefore = before }
                apply(next)
                loaded = true
                problem = nil
                backoff = 1
                first = false
                if finished { await loadReceipts() }
                if next.more { continue }
            } catch is CancellationError {
                return
            } catch let error as JarvisError {
                if case .gone = error { gone = true; problem = "This session isn’t on your Mac any more."; return }
                problem = EdenCodeProblem.describe(error)
                try? await Task.sleep(for: .seconds(backoff))
                backoff = min(30, backoff * 2)
            } catch {
                if Task.isCancelled { return }
                problem = EdenCodeProblem.describe(error)
                try? await Task.sleep(for: .seconds(backoff))
                backoff = min(30, backoff * 2)
            }
        }
    }

    func loadReceipts() async {
        let found: PhoneReceipts
        do {
            found = try await backend.receipts(id: id)
        } catch {
            // (The turn's cost and counts are still wanted: asked again a little later.)
            receiptsTries += 1
            guard receiptsTries <= 5, receiptsRetry == nil else { return }
            let wait = Self.receiptsBackoff * (1 << (receiptsTries - 1))
            receiptsRetry = Task { [weak self] in
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self else { return }
                self.receiptsRetry = nil
                await self.loadReceipts()
            }
            return
        }
        receiptsTries = 0
        receipts = found.receipts
        receiptsFetched = true
        askForNewReceipts()  // (one that came while these were on their way)
    }

    /// The newest receipt (the Changes screen's card).
    var latestReceipt: PhoneReceipt? { receipts.last }

    // MARK: - The composer

    /// Sends: into the running step when steer is true (and it's working), else queued as the
    /// Mac's composer queues it.
    /// `files`: the Mac paths of videos and documents uploaded first (BigFiles).
    func send(_ text: String, steer: Bool, pictures: [CodeAttachment] = [], files: [String] = []) async -> Bool {
        let text = text.trimmed
        guard !text.isEmpty || !pictures.isEmpty || !files.isEmpty else { return false }
        sending = true
        defer { sending = false }
        let busy = working
        do {
            let ok: PhoneOK
            let steering = steer && busy && pictures.isEmpty && files.isEmpty
            if !files.isEmpty {
                ok = try await backend.send(id: id, text: text, pictures: pictures, files: files)
            } else if !pictures.isEmpty {
                ok = try await backend.send(id: id, text: text, pictures: pictures)
            } else if steering {
                ok = try await backend.steer(id: id, text: text)
            } else {
                ok = try await backend.send(id: id, text: text)
            }
            if !ok.ok {
                problem = "Your Mac didn’t take that. Too many messages may be waiting."
            } else if busy {
                // Sent while it works, the message waits on the Mac (it shows in the transcript
                // only once the session takes it up): say where it went, for a moment.
                note(Self.sentNote(steered: steering && ok.steered))
            }
            return ok.ok
        } catch {
            problem = EdenCodeProblem.describe(error)
            return false
        }
    }

    func stop() async {
        _ = try? await backend.stop(id: id)
    }

    /// Where a message sent while the session works went: into the running step, or the queue.
    nonisolated static func sentNote(steered: Bool) -> String {
        steered ? "Steered into the running step." : "Queued: it goes in when the session finishes this step."
    }

    /// Says something above the input bar for a few seconds (a newer note keeps its own time).
    @ObservationIgnored private var noted = 0
    func note(_ text: String, for seconds: Double = 6) {
        noted += 1
        let mine = noted
        said = text
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, self.noted == mine, self.said == text else { return }
            self.said = nil
        }
    }

    /// Background jobs asked to stop that the Mac still lists (their Stop says "Stopping…").
    private(set) var stoppingJobs: Set<String> = []

    /// Stops one background job, as the Mac window's Stop does (task_bg_stop, through the
    /// companion's code action; there is no "stop all"). Its row says so until the Mac's list
    /// drops it; one that's still there after a while can be stopped again.
    func stopBackground(_ job: PhoneView.Job) async {
        guard !stoppingJobs.contains(job.id) else { return }
        stoppingJobs.insert(job.id)
        do {
            let result = try await backend.action("bg_stop", session: id, ["bg": .string(job.id)], timeout: 15)
            if !result.ok {
                stoppingJobs.remove(job.id)
                problem = result.said.isEmpty ? "Your Mac didn’t stop “\(job.name)”." : result.said
                return
            }
        } catch {
            stoppingJobs.remove(job.id)
            problem = EdenCodeProblem.describe(error)
            return
        }
        try? await Task.sleep(for: .seconds(Self.stopPatience))
        stoppingJobs.remove(job.id)
    }

    /// How long a job asked to stop says "Stopping…" before its Stop comes back.
    static var stopPatience: Double = 12

    func setMode(_ mode: String) async {
        if CodeModes.beyondPhone.contains(where: { $0.id == mode }) {
            await setModeLikeTheWindow(mode)
            return
        }
        do {
            let ok = try await backend.setMode(id: id, mode: mode)
            said = ok.said.isEmpty ? nil : ok.said
            if ok.ok { view.mode = mode; view.modeLabel = CodeModes.name(mode) }
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    /// Plan and Bypass permissions: the window's own mode command (companion_code's mode
    /// action, task_mode), which the Mac lets the app ask for only after its Face ID: Bypass
    /// asks for Face ID (or Touch ID) here first, every time it's switched on.
    func setModeLikeTheWindow(_ mode: String) async {
        if mode == "auto" {
            guard await OwnerCheck.confirm("Let this session run anything on your Mac without asking") else { return }
        }
        do {
            let result = try await backend.action("mode", session: id, ["mode": .string(mode)], timeout: 15)
            said = result.said.isEmpty ? nil : result.said
            if result.ok { view.mode = mode; view.modeLabel = CodeModes.name(mode) }
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    func setModel(_ model: PhoneOptions.Model) async {
        do {
            let ok = try await backend.setModel(id: id, ref: model.ref)
            said = ok.said.isEmpty ? nil : ok.said
            if ok.ok { view.model = model.ref; view.modelLabel = model.name; view.router = model.router }
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    /// A Claude account picked for the session (nil: Automatic) while the Mac hasn't answered:
    /// the picker shows it checked at once.
    private(set) var pickingAccount: String??

    /// Sets the session's Claude account (an account's id, "" for Claude Code's own; nil:
    /// Automatic), as the Mac's model menu does. Messages held by the weekly stop go on the
    /// account picked; the Mac's account and hold come back with its answer, so the banner and
    /// the picker change at once, before the next long poll.
    @discardableResult
    func setAccount(_ account: String?) async -> Bool {
        pickingAccount = .some(account)
        defer { pickingAccount = nil }
        do {
            let reply = try await backend.setAccount(id: id, account: account)
            if let claude = reply.claude { view.claude = claude }
            view.hold = reply.hold
            if reply.ok {
                if !reply.said.isEmpty { note(reply.said) }
            } else {
                problem = reply.said.isEmpty ? "Your Mac didn’t switch the account." : reply.said
            }
            return reply.ok
        } catch {
            problem = EdenCodeProblem.describe(error)
            return false
        }
    }

    /// The effort it thinks at from its next step (the input box's sheet): the Mac window's
    /// own effort action (companion_code "effort", task_effort), as the iPad's Commands pane
    /// sends it.
    func setEffort(_ effort: String) async {
        guard !effort.isEmpty, effort != view.effort else { return }
        do {
            let result = try await backend.action("effort", session: id, ["effort": .string(effort)], timeout: 15)
            said = result.said.isEmpty ? nil : result.said
            if result.ok { view.effort = effort } else if result.said.isEmpty { problem = "Your Mac didn’t change the effort." }
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    func land() async { await copyAction { try await self.backend.land(id: self.id) } }
    func discard() async { await copyAction { try await self.backend.discard(id: self.id) } }

    private func copyAction(_ run: @escaping () async throws -> PhoneOK) async {
        do {
            said = try await run().said
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    // MARK: - What the transcript shows

    /// Rows as the screen draws them: a user bubble, a run of steps, a reply, a note.
    enum Row: Identifiable, Equatable {
        case user(PhoneEntry)
        case steps([PhoneEntry])
        case reply(PhoneEntry)
        case note(PhoneEntry)
        case artifact(PhoneEntry)

        var id: String {
            switch self {
            case .user(let e): "u\(e.i)"
            case .steps(let list): "s\(list.first?.i ?? 0)"
            case .reply(let e): "r\(e.i)"
            case .note(let e): "n\(e.i)"
            case .artifact(let e): "a\(e.i)"
            }
        }
    }

    nonisolated static func rows(_ entries: [PhoneEntry]) -> [Row] {
        var rows: [Row] = []
        var steps: [PhoneEntry] = []
        func flush() {
            if !steps.isEmpty { rows.append(.steps(steps)); steps = [] }
        }
        for entry in entries {
            switch entry.role {
            case .tool: steps.append(entry)
            case .user: flush(); rows.append(.user(entry))
            case .assistant: flush(); rows.append(.reply(entry))
            case .note: flush(); rows.append(.note(entry))
            case .artifact: flush(); rows.append(.artifact(entry))
            }
        }
        flush()
        return rows
    }

    /// What G1 draws: the rows without the step that is running now, which the one live
    /// status line under the transcript says instead ("Running tests · 3 of 41").
    nonisolated static func visibleRows(_ rows: [Row], working: Bool) -> [Row] {
        guard working, case .steps(var steps)? = rows.last, steps.last?.stepRunning == true else { return rows }
        var kept = Array(rows.dropLast())
        steps.removeLast()
        if !steps.isEmpty { kept.append(.steps(steps)) }
        return kept
    }

    /// For VoiceOver: "Working: Running tests", "Finished".
    var statusLine: String {
        switch view.status {
        case .working: view.doing.isEmpty ? "Working" : "Working: \(view.doing)"
        case .needsYou: "Needs you"
        case .done: "Finished"
        case .failed: "Failed"
        default: view.status.label
        }
    }
}
