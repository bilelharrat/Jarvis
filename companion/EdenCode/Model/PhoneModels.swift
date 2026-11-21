import Foundation

// What the Mac's /api/code/phone/* calls answer (docs/eden-code-phone.md), read as leniently
// as the rest of the companion API (Shared/Decoding.swift): a field that goes missing or
// changes type falls back, a list item that doesn't decode is skipped.

/// A session in the list: `{id, title, project, status, mode, mode_label, model, cost_usd, updated_at,
/// archived, step, step_since}`.
struct PhoneSummary: Identifiable, Equatable, Hashable, Sendable, Decodable {
    var id: Int
    var title: String
    var project: String
    var status: CodeStatus
    var mode: String
    var modeLabel: String
    var model: String
    var costUSD: Double
    var updatedAt: Date?
    /// A working session's step under way ("Running tests · 3 of 41") and when it began, for
    /// the iPhone's list of sessions (2026-11-11); "" and nil from an older Mac.
    var step: String
    var stepSince: Date?
    /// Archived in the Mac window's sidebar (or swiped away here): off the iPhone's list.
    var archived: Bool
    /// Its messages wait (the weekly stop on its Claude account, a spending cap): the list
    /// says "On hold" (2026-11-20).
    var held: Bool

    init(id: Int, title: String, project: String, status: CodeStatus, mode: String = "ask", modeLabel: String = "Manual",
         model: String = "", costUSD: Double = 0, updatedAt: Date? = nil, step: String = "", stepSince: Date? = nil,
         archived: Bool = false, held: Bool = false) {
        self.id = id
        self.title = title
        self.project = project
        self.status = status
        self.mode = mode
        self.modeLabel = modeLabel
        self.model = model
        self.costUSD = costUSD
        self.updatedAt = updatedAt
        self.step = step
        self.stepSince = stepSince
        self.archived = archived
        self.held = held
    }

    private enum Key: String, CodingKey {
        case id, title, project, status, mode, model, step, archived, held
        case modeLabel = "mode_label"
        case costUSD = "cost_usd"
        case updatedAt = "updated_at"
        case stepSince = "step_since"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard let id = c.integer(.id) else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "session without an id"))
        }
        self.id = id
        project = c.text(.project) ?? ""
        title = c.text(.title).flatMap { $0.trimmed.isEmpty ? nil : $0 } ?? (project.isEmpty ? "Eden Code" : project)
        status = c.object(CodeStatus.self, .status) ?? .unknown
        mode = c.text(.mode) ?? ""
        modeLabel = c.text(.modeLabel) ?? CodeModes.name(mode)
        model = c.text(.model) ?? ""
        costUSD = c.number(.costUSD) ?? 0
        updatedAt = c.date(.updatedAt)
        step = c.text(.step)?.trimmed ?? ""
        stepSince = c.date(.stepSince)
        archived = c.flag(.archived) ?? false
        held = c.flag(.held) ?? false
    }
}

/// A card that waits on the owner: the companion's Approval, and what the phone may do with it.
struct PhoneCard: Identifiable, Equatable, Sendable, Decodable {
    var approval: Approval
    /// Only its "no" is taken from the phone (Touch ID on the Mac, a risky step's, a tap-only one).
    var macOnly: Bool
    /// Face ID before a yes on the iPhone (a command to run, an "always allow").
    var faceID: Bool
    /// The tool it's for ("Bash", "Edit"…), when the Mac says.
    var tool: String
    /// The isolated copy's slug, for a Land or Discard card the phone put up.
    var copy: String?
    /// The step's own few words ("Run a database migration": a Bash call's description), when
    /// the Mac sends them (2026-11-11); "" otherwise.
    var summary: String

    var id: String { approval.id }
    var taskID: Int? { approval.taskID }

    init(approval: Approval, macOnly: Bool = false, faceID: Bool = false, tool: String = "", copy: String? = nil, summary: String = "") {
        self.approval = approval
        self.macOnly = macOnly
        self.faceID = faceID
        self.tool = tool
        self.copy = copy
        self.summary = summary
    }

    private enum Key: String, CodingKey {
        case tool, copy, summary, question
        case macOnly = "mac_only"
        case faceID = "face_id"
    }

    /// What a card asks when the Mac sends no question (the companion's own words name the
    /// Eden Secretary app, which this one never shows).
    static let noQuestion = "Eden Code needs your OK."

    init(from decoder: Decoder) throws {
        approval = try Approval(from: decoder)
        let c = try decoder.container(keyedBy: Key.self)
        if (c.text(.question)?.trimmed ?? "").isEmpty { approval.question = Self.noQuestion }
        macOnly = c.flag(.macOnly) ?? false
        tool = c.text(.tool) ?? ""
        faceID = c.flag(.faceID) ?? (tool == "Bash")
        copy = c.text(.copy).flatMap { $0.isEmpty ? nil : $0 }
        summary = c.text(.summary)?.trimmed ?? ""
    }

    /// The answers that say yes (every choice but the no).
    var yesChoices: [ApprovalChoice] {
        let no = noChoice.id
        return approval.choices.filter { !$0.isNegative && $0.id != no }
    }
    /// The no: the negative one; a Claude question's Skip, a plan's Keep planning (a Mac's
    /// "skip" and "plan_keep" read as yeses before, so a question showed Skip twice).
    var noChoice: ApprovalChoice {
        approval.choices.first(where: \.isNegative)
            ?? approval.choices.first { ["skip", "plan_keep"].contains($0.id.lowercased()) }
            ?? ApprovalChoice(id: "deny", label: "Deny")
    }
    /// A yes that allows from now on ("Yes, and don't ask again for wrangler d1 commands in askeden").
    func isStanding(_ choice: ApprovalChoice) -> Bool {
        "\(choice.id) \(choice.label)".lowercased().contains("always")
    }
    /// Face ID before this answer.
    func needsFaceID(_ choice: ApprovalChoice) -> Bool {
        !choice.isNegative && choice.id != noChoice.id && (faceID || isStanding(choice))
    }

    /// A Claude plan to approve (ExitPlanMode: Go, auto-accept edits / Go, ask before edits /
    /// Keep planning): its answers are options, as a question's are.
    var isPlan: Bool { approval.askKind == "plan" || tool == "ExitPlanMode" }

    /// The plain yes (Allow): the first yes that isn't a standing one.
    var allowChoice: ApprovalChoice? { yesChoices.first { !isStanding($0) } }
    /// "Always for this command": the Mac's standing yes, when it offers one.
    var standingChoice: ApprovalChoice? { yesChoices.first(where: isStanding) }
    /// The small link under Allow: the Mac's other yes ("Always for this command", "Allow all
    /// edits this session"), when it has one.
    var linkChoice: ApprovalChoice? {
        let allow = allowChoice?.id
        return standingChoice ?? yesChoices.first { $0.id != allow }
    }

    /// The link's words: "Always for this command" for a command's standing yes (its scope is
    /// what Face ID then says), the Mac's own words otherwise.
    func linkWords(_ choice: ApprovalChoice) -> String {
        if isStanding(choice) { return tool == "Bash" ? "Always for this command" : "Always allow this" }
        if choice.id == "allow_edits" { return "Allow all edits this session" }
        return choice.label
    }

    /// The iPhone's small card above the input box (redesign 4 A): a yes-or-no on a step
    /// (Deny, Allow, maybe Always). A question, a plan and a card only the Mac may allow keep
    /// the full card (their options, or the Mac's own answer), above the input box too.
    var compact: Bool { !approval.isQuestion && !isPlan && !macOnly && allowChoice != nil }

    /// The card's one line: the step's own words when the Mac sends them ("Run a database
    /// migration"), else the question without its "Eden Code in askeden wants to" ("Run a
    /// command"), else the question.
    var line: String {
        if !summary.isEmpty { return summary }
        let question = approval.question.trimmed
        if let wants = question.range(of: " wants to ") {
            let rest = question[wants.upperBound...]
            if !rest.isEmpty { return rest.prefix(1).uppercased() + rest.dropFirst() }
        }
        return question
    }

    /// The command (or what the step touches), without the Mac's "$ " prompt.
    var command: String {
        let detail = approval.detail
        return detail.hasPrefix("$ ") ? String(detail.dropFirst(2)) : detail
    }

    /// What the words typed in the input box answer while this card waits: a question's own
    /// words ("other"), a plan's Keep planning (with what to change), else the no (with what
    /// to do instead: the Mac's "No, and tell Claude what to do differently").
    var wordsChoice: ApprovalChoice {
        if approval.isQuestion, approval.freeChoices.contains("other") { return ApprovalChoice(id: "other", label: "Other") }
        return noChoice
    }

    /// What the input box says under this card: what typing there does (wordsChoice).
    var boxPrompt: String {
        if approval.isQuestion { return "Or answer in your own words…" }
        if isPlan { return "Or say what to change…" }
        return "Or say what to do instead…"
    }

    /// What Face ID says before a standing yes: its scope, in the Mac's words ("Don't ask
    /// again for wrangler d1 commands in askeden").
    func standingReason(_ choice: ApprovalChoice) -> String {
        var words = choice.label.trimmed
        for lead in ["Yes, and ", "Yes and ", "Yes, "] where words.hasPrefix(lead) {
            words = String(words.dropFirst(lead.count))
            break
        }
        guard !words.isEmpty else { return "Allow this from now on" }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}

/// An Exterminator Mode run.
struct PhoneRun: Identifiable, Equatable, Sendable, Decodable {
    var id: String
    var project: String
    var state: String
    var round: Int
    var rounds: Int
    var step: String
    var spent: Double
    var spendCap: Double
    var taskID: Int?
    var found: Int
    var fixed: Int

    private enum Key: String, CodingKey {
        case id, project, state, round, rounds, step, spent, found, fixed
        case spendCap = "spend_cap"
        case taskID = "task_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.text(.id) ?? UUID().uuidString
        project = c.text(.project) ?? ""
        state = c.text(.state) ?? ""
        round = c.integer(.round) ?? 0
        rounds = c.integer(.rounds) ?? 0
        step = c.text(.step) ?? ""
        spent = c.number(.spent) ?? 0
        spendCap = c.number(.spendCap) ?? 0
        taskID = c.integer(.taskID)
        found = c.integer(.found) ?? 0
        fixed = c.integer(.fixed) ?? 0
    }

    /// "Round 2 of 3 · fix · 4 found, 1 fixed · $1.50 of $10.00"
    var line: String {
        var parts: [String] = []
        if rounds > 0 { parts.append("Round \(round) of \(rounds)") }
        if !step.isEmpty { parts.append(step) }
        parts.append("\(found) found, \(fixed) fixed")
        if spendCap > 0 { parts.append("\(Money.text(spent)) of \(Money.text(spendCap))") }
        return parts.joined(separator: " · ")
    }
}

/// GET /home.
struct PhoneHome: Equatable, Sendable, Decodable {
    struct Pinned: Equatable, Sendable, Decodable {
        var id: Int
        var title: String
        /// Epoch milliseconds.
        var at: Double

        private enum Key: String, CodingKey { case id, title, at }

        init(id: Int, title: String, at: Double) {
            self.id = id
            self.title = title
            self.at = at
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.integer(.id) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "pin without an id"))
            }
            self.id = id
            title = c.text(.title) ?? ""
            at = c.number(.at) ?? 0
        }
    }

    var sessions: [PhoneSummary] = []
    var attention: [PhoneCard] = []
    var pinned: Pinned?
    var exterminator: [PhoneRun] = []

    init(sessions: [PhoneSummary] = [], attention: [PhoneCard] = [], pinned: Pinned? = nil, exterminator: [PhoneRun] = []) {
        self.sessions = sessions
        self.attention = attention
        self.pinned = pinned
        self.exterminator = exterminator
    }

    private enum Key: String, CodingKey { case sessions, attention, pinned, exterminator }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        sessions = c.list(PhoneSummary.self, .sessions)
        attention = c.list(PhoneCard.self, .attention)
        pinned = c.object(Pinned.self, .pinned)
        exterminator = c.list(PhoneRun.self, .exterminator)
    }

    /// Sessions by project, in the order their newest session comes.
    var byProject: [(project: String, sessions: [PhoneSummary])] {
        var order: [String] = []
        var groups: [String: [PhoneSummary]] = [:]
        for session in sessions {
            let key = session.project.isEmpty ? "Other" : session.project
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(session)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    var needsYouCount: Int { max(attention.count, sessions.filter { $0.status == .needsYou }.count) }

    /// Waits on the owner: a card for it, or its status says so.
    func needsYou(_ session: PhoneSummary) -> Bool {
        session.status == .needsYou || attention.contains { $0.taskID == session.id }
    }

    /// The question a session waits on: its first card's.
    func question(for session: PhoneSummary) -> String? {
        attention.first { $0.taskID == session.id }?.approval.question
    }

    /// The cards that wait on a session.
    func cardCount(for session: PhoneSummary) -> Int {
        attention.reduce(0) { $0 + ($1.taskID == session.id ? 1 : 0) }
    }

    /// The other sessions that wait on the owner (the back button's count inside a session).
    func needsYouCount(besides id: Int) -> Int {
        sessions.reduce(0) { $0 + ($1.id != id && needsYou($1) ? 1 : 0) }
    }

    /// A group on the iPhone's home (1 A, 2026-11-11).
    struct HomeSection: Equatable, Identifiable {
        enum Kind: String, Equatable { case needsYou, working, recent }
        var kind: Kind
        var sessions: [PhoneSummary]
        var id: Kind { kind }
        var title: String {
            switch kind {
            case .needsYou: "Needs you"
            case .working: "Working"
            case .recent: "Recent"
            }
        }
    }

    /// The iPhone's home: Needs you (a card or its status says so; newest first), Working (in
    /// the Mac's order, the newest session first: steady while they work, where the time of
    /// their last step would reorder them every few seconds), then Recent (newest first). An
    /// archived session leaves the list, unless it waits on the owner. Empty groups go.
    func homeSections() -> [HomeSection] {
        var waiting: [PhoneSummary] = [], working: [PhoneSummary] = [], recent: [PhoneSummary] = []
        for session in sessions {
            let needs = needsYou(session)
            if session.archived && !needs { continue }
            if needs {
                waiting.append(session)
            } else if session.status == .working {
                working.append(session)
            } else {
                recent.append(session)
            }
        }
        return [HomeSection(kind: .needsYou, sessions: Self.newestFirst(waiting)),
                HomeSection(kind: .working, sessions: working),
                HomeSection(kind: .recent, sessions: Self.newestFirst(recent))].filter { !$0.sessions.isEmpty }
    }

    /// A project for the new-session bar's chip: the Mac's (branch), when it was used last
    /// (its newest session) and how many of its sessions work now.
    struct RecentProject: Equatable, Identifiable {
        var project: PhoneOptions.Project
        var usedAt: Date?
        var working: Int
        var id: String { project.name }
    }

    /// The Mac's projects, the ones used last first (by their newest session), the rest in
    /// the Mac's order.
    func projectsByUse(_ projects: [PhoneOptions.Project]) -> [RecentProject] {
        var used: [String: Date] = [:], working: [String: Int] = [:]
        for session in sessions {
            if session.status == .working { working[session.project, default: 0] += 1 }
            if let at = session.updatedAt, at > used[session.project] ?? .distantPast { used[session.project] = at }
        }
        let rows = projects.enumerated().map { index, project in
            (index, RecentProject(project: project, usedAt: used[project.name], working: working[project.name] ?? 0))
        }
        return rows.sorted { a, b in
            let at = a.1.usedAt ?? .distantPast, bt = b.1.usedAt ?? .distantPast
            return at != bt ? at > bt : a.0 < b.0
        }.map(\.1)
    }

    /// What the app opens on (G1): the session that waits on the owner, else the newest one.
    var landingID: Int? {
        if let waiting = sessions.first(where: needsYou) { return waiting.id }
        return Self.newestFirst(sessions).first?.id
    }

    /// Newest first by updated_at; the Mac's own order where it doesn't say.
    static func newestFirst(_ list: [PhoneSummary]) -> [PhoneSummary] {
        list.enumerated().sorted { a, b in
            let at = a.element.updatedAt ?? .distantPast, bt = b.element.updatedAt ?? .distantPast
            return at != bt ? at > bt : a.offset < b.offset
        }.map(\.element)
    }

    /// A group in the drawer (G2): "Today", "Yesterday", "Earlier".
    struct DrawerGroup: Equatable {
        var title: String
        var sessions: [PhoneSummary]
    }

    /// The drawer's one flat list: Today (what needs the owner first, then
    /// newest first), Yesterday, Earlier. A session that is working or waiting is
    /// always Today's, whenever it began; one the Mac gives no time is Earlier's. The search
    /// matches the title or the project.
    func drawerGroups(query: String = "", now: Date = Date(), calendar: Calendar = .current) -> [DrawerGroup] {
        let query = query.trimmed.lowercased()
        let kept = Self.newestFirst(sessions).filter {
            query.isEmpty || $0.title.lowercased().contains(query) || $0.project.lowercased().contains(query)
        }
        var today: [PhoneSummary] = [], yesterday: [PhoneSummary] = [], earlier: [PhoneSummary] = []
        for session in kept {
            if needsYou(session) || session.status == .working {
                today.append(session)
            } else if let at = session.updatedAt, calendar.isDate(at, inSameDayAs: now) {
                today.append(session)
            } else if let at = session.updatedAt, let before = calendar.date(byAdding: .day, value: -1, to: now),
                      calendar.isDate(at, inSameDayAs: before) {
                yesterday.append(session)
            } else {
                earlier.append(session)
            }
        }
        // What needs the owner first; the rest stays newest first.
        func rank(_ s: PhoneSummary) -> Int { needsYou(s) ? 0 : 1 }
        today = today.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        return [DrawerGroup(title: "Today", sessions: today), DrawerGroup(title: "Yesterday", sessions: yesterday),
                DrawerGroup(title: "Earlier", sessions: earlier)].filter { !$0.sessions.isEmpty }
    }
}

/// GET /options.
struct PhoneOptions: Equatable, Sendable, Decodable {
    struct Model: Identifiable, Equatable, Hashable, Sendable, Decodable {
        var ref: String
        var name: String
        var group: String
        var needsKey: Bool
        /// One quiet line under the name: Model Router's "Picks the model and effort for each
        /// message", what a keyless model needs, an owner's own model's provider.
        var note: String
        /// Model Router (ref "router"): routing on rather than a model (docs/eden-code-phone.md).
        var router: Bool
        var id: String { ref }

        init(ref: String, name: String, group: String = "", needsKey: Bool = false, note: String = "", router: Bool = false) {
            self.ref = ref
            self.name = name
            self.group = group
            self.needsKey = needsKey
            self.note = note
            self.router = router
        }

        private enum Key: String, CodingKey {
            case ref, name, group, note, router
            case needsKey = "needs_key"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let ref = c.text(.ref), !ref.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "model without a ref"))
            }
            self.ref = ref
            name = c.text(.name) ?? ref
            group = c.text(.group) ?? ""
            needsKey = c.flag(.needsKey) ?? false
            note = c.text(.note) ?? ""
            router = c.flag(.router) ?? (ref == ModelMenu.routerRef)
            // An older Mac sent raw ids ("kimi-k2.7-code") for the owner's own models.
            name = ModelMenu.friendly(name, ref: ref)
        }
    }

    struct Mode: Identifiable, Equatable, Hashable, Sendable, Decodable {
        var id: String
        var name: String
        /// The input bar's pill: "Bypass", not "Bypass permissions" (app.js JC_MODES short).
        var short: String

        init(id: String, name: String, short: String? = nil) {
            self.id = id
            self.name = name
            self.short = short ?? CodeModes.short(id, name: name)
        }

        private enum Key: String, CodingKey { case id, name, short }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.text(.id), !id.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "mode without an id"))
            }
            self.id = id
            name = c.text(.name) ?? CodeModes.name(id)
            short = c.text(.short) ?? CodeModes.short(id, name: name)
        }
    }

    struct Project: Identifiable, Equatable, Hashable, Sendable, Decodable {
        var name: String
        var branch: String
        var running: Int
        var id: String { name }

        init(name: String, branch: String = "", running: Int = 0) {
            self.name = name
            self.branch = branch
            self.running = running
        }

        private enum Key: String, CodingKey { case name, branch, running }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let name = c.text(.name), !name.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "project without a name"))
            }
            self.name = name
            branch = c.text(.branch) ?? ""
            running = c.integer(.running) ?? 0
        }
    }

    var models: [Model] = []
    var modes: [Mode] = CodeModes.phone
    var projects: [Project] = []
    var defaultModel = ""
    var defaultMode = "ask"
    /// The efforts a new session can start at (low … max), when the Mac says (2026-11-11), and
    /// the one it starts at unless picked ("": the Mac's own default).
    var efforts: [String] = []
    var defaultEffort = ""

    init(models: [Model] = [], modes: [Mode] = CodeModes.phone, projects: [Project] = [], defaultModel: String = "", defaultMode: String = "ask",
         efforts: [String] = [], defaultEffort: String = "") {
        self.models = models
        self.modes = modes
        self.projects = projects
        self.defaultModel = defaultModel
        self.defaultMode = defaultMode
        self.efforts = efforts
        self.defaultEffort = defaultEffort
    }

    private enum Key: String, CodingKey { case models, modes, projects, defaults, efforts }
    private enum DefaultsKey: String, CodingKey { case model, mode, effort }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        models = c.list(Model.self, .models)
        let modes = c.list(Mode.self, .modes)
        self.modes = modes.isEmpty ? CodeModes.phone : modes
        projects = c.list(Project.self, .projects)
        efforts = c.list(String.self, .efforts).filter { !$0.isEmpty }
        if let d = try? c.nestedContainer(keyedBy: DefaultsKey.self, forKey: .defaults) {
            defaultModel = d.text(.model) ?? ""
            defaultMode = d.text(.mode) ?? "ask"
            defaultEffort = d.text(.effort) ?? ""
        }
    }

    func modelName(_ ref: String) -> String {
        models.first(where: { $0.ref == ref })?.name ?? ref
    }
}

/// The permission modes, as the Mac names them, and the two a phone may pick.
enum CodeModes {
    static let phone = [PhoneOptions.Mode(id: "ask", name: "Manual"), PhoneOptions.Mode(id: "edits", name: "Accept edits")]
    /// What a running session's mode menu adds to those (2026-11-04): Plan, and Bypass
    /// permissions behind Face ID (SessionModel.setModeLikeTheWindow).
    static let beyondPhone = [PhoneOptions.Mode(id: "plan", name: "Plan"), PhoneOptions.Mode(id: "auto", name: "Bypass permissions")]

    /// A session's menu: the phone's modes, then Plan and Bypass.
    static func forSession(_ base: [PhoneOptions.Mode]) -> [PhoneOptions.Mode] {
        base + beyondPhone.filter { extra in !base.contains { $0.id == extra.id } }
    }

    static func name(_ id: String) -> String {
        switch id {
        case "plan": "Plan"
        case "ask": "Manual"
        case "edits": "Accept edits"
        case "smart": "Auto"
        case "auto": "Bypass permissions"
        default: id
        }
    }

    /// The input bar's pill's words: app.js JC_MODES' short where it has one.
    static func short(_ id: String, name: String? = nil) -> String {
        id == "auto" ? "Bypass" : (name ?? self.name(id))
    }

    static func symbol(_ id: String) -> String {
        switch id {
        case "plan": "list.bullet.clipboard"
        case "edits": "pencil.line"
        case "smart": "sparkles"
        case "auto": "exclamationmark.shield"
        default: "hand.raised"
        }
    }
}

/// A session's effort, as the Mac's window names it (app.js EFFORT_NAMES).
enum CodeEfforts {
    static let all = ["low", "medium", "high", "xhigh", "max"]

    static func name(_ id: String) -> String {
        switch id {
        case "low": "Low"
        case "medium": "Medium"
        case "high": "High"
        case "xhigh": "Extra high"
        case "max": "Max"
        default: id.prefix(1).uppercased() + id.dropFirst()
        }
    }
}

/// The times on the iPhone's list of sessions (2026-11-11): when each last did something
/// ("9 min", "1 hr", "Yesterday", "Sunday", "Oct 12"), and in the project menu "25 min ago".
/// A working session's own time counts up on its row (Text(timerInterval:), no timer here).
enum HomeTime {
    static func when(_ date: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date else { return "" }
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "Now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min" }
        if calendar.isDate(date, inSameDayAs: now) { return "\(Int(seconds / 3600)) hr" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: before) {
            return "Yesterday"
        }
        if seconds < 6 * 86_400 { return format(date, "EEEE", calendar) }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return format(date, sameYear ? "MMMd" : "yMMMd", calendar)
    }

    /// "25 min ago", "1 hr ago", "Yesterday": the project menu's line.
    static func ago(_ date: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        let said = when(date, now: now, calendar: calendar)
        if said == "Now" { return "just now" }
        return said.hasSuffix(" min") || said.hasSuffix(" hr") ? said + " ago" : said
    }

    /// How long a step has run, in words for VoiceOver ("1 minute, 42 seconds").
    static func spoken(since: Date, now: Date = Date()) -> String {
        spokenFormatter.string(from: max(0, now.timeIntervalSince(since))) ?? ""
    }

    private static let spokenFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.maximumUnitCount = 2
        return formatter
    }()

    nonisolated(unsafe) private static var formatters: [String: DateFormatter] = [:]
    private static let lock = NSLock()

    private static func format(_ date: Date, _ template: String, _ calendar: Calendar) -> String {
        lock.withLock {
            let locale = calendar.locale ?? Locale.current
            let key = "\(template)|\(calendar.timeZone.identifier)|\(locale.identifier)"
            let formatter = formatters[key] ?? {
                let made = DateFormatter()
                made.locale = locale
                made.calendar = calendar
                made.timeZone = calendar.timeZone
                made.setLocalizedDateFormatFromTemplate(template)
                formatters[key] = made
                return made
            }()
            return formatter.string(from: date)
        }
    }
}

/// One transcript entry: `{i, role: user | assistant | tool | note, text, at}`.
struct PhoneEntry: Identifiable, Equatable, Sendable, Decodable {
    enum Role: String, Sendable {
        case user, assistant, tool, note, artifact
    }

    /// An artifact the session made or changed (a mockup, a page, a diagram): which one and
    /// which version, for its card.
    struct Artifact: Equatable, Sendable {
        var aid: String
        var version: Int
        var title: String
        var kind: String
    }

    var i: Int
    var role: Role
    var text: String
    var at: Date?
    var artifact: Artifact?
    var id: Int { i }

    init(i: Int, role: Role, text: String, at: Date? = nil) {
        self.i = i
        self.role = role
        self.text = text
        self.at = at
    }

    private enum Key: String, CodingKey { case i, role, text, at, aid, version, title, kind }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard let i = c.integer(.i) else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "entry without i"))
        }
        self.i = i
        role = Role(rawValue: (c.text(.role) ?? "").lowercased()) ?? .note
        text = c.text(.text) ?? ""
        at = c.date(.at)
        if role == .artifact {
            if let aid = c.text(.aid), !aid.isEmpty {
                artifact = Artifact(aid: aid, version: c.integer(.version) ?? 1, title: c.text(.title) ?? "", kind: c.text(.kind) ?? "")
            } else {
                role = .note
            }
        }
    }

    /// A step's line: "✓ Read file", or "◌ Running tests" while it runs. The Mac sums a step
    /// up as its first line ("Read share.js", "Bash npm test → 41 passed").
    var stepLine: String {
        text.split(separator: "\n", maxSplits: 1).first.map(String.init)?.trimmed ?? text
    }

    var stepFailed: Bool {
        let lower = text.lowercased()
        return lower.contains("error") && (lower.contains("✗") || lower.hasPrefix("failed") || lower.contains(" failed"))
    }

    var stepRunning: Bool { text.lowercased().contains("running…") || text.hasSuffix("…") }
}

/// GET /session: the live view of one session.
struct PhoneView: Equatable, Sendable, Decodable {
    struct Todo: Equatable, Hashable, Sendable, Decodable {
        var text: String
        var done: Bool
        private enum Key: String, CodingKey { case text, done }

        init(text: String, done: Bool) {
            self.text = text
            self.done = done
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            text = c.text(.text) ?? ""
            done = c.flag(.done) ?? false
        }
    }

    struct Copy: Equatable, Sendable, Decodable {
        var branch: String
        var into: String
        var busy: Bool
        private enum Key: String, CodingKey { case branch, into, busy }

        init(branch: String, into: String, busy: Bool) {
            self.branch = branch
            self.into = into
            self.busy = busy
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            branch = c.text(.branch) ?? ""
            into = c.text(.into) ?? ""
            busy = c.flag(.busy) ?? false
        }
    }

    /// A shell or agent the session started in the background (code_phone.view's "background":
    /// `{id, name, kind, status, last}`, oldest first), until it ends.
    struct Job: Identifiable, Equatable, Hashable, Sendable, Decodable {
        var id: String
        var name: String
        var kind = ""
        /// Its progress: the last tool it used.
        var last = ""
        private enum Key: String, CodingKey { case id, name, description, kind, last }

        init(id: String, name: String, kind: String = "", last: String = "") {
            self.id = id
            self.name = name
            self.kind = kind
            self.last = last
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.text(.id), !id.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "a job without an id"))
            }
            self.id = id
            kind = c.text(.kind) ?? ""
            last = c.text(.last) ?? ""
            // (As the Mac window names it: its description, else its kind.)
            let named = [c.text(.name), c.text(.description), kind].compactMap { $0?.trimmed }.first { !$0.isEmpty }
            name = named ?? "Background task"
        }
    }

    /// A message that waits on the Mac for the session to take it (its queue, oldest first).
    struct Queued: Identifiable, Equatable, Hashable, Sendable, Decodable {
        var id: String
        var text: String
        private enum Key: String, CodingKey { case id, text }

        init(id: String, text: String) {
            self.id = id
            self.text = text
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.text(.id), !id.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "a queued message without an id"))
            }
            self.id = id
            text = c.text(.text) ?? ""
        }
    }

    var id: Int
    var title = ""
    var project = ""
    var status: CodeStatus = .unknown
    var doing = ""
    var mode = "ask"
    var modeLabel = "Manual"
    var model = ""
    var modelLabel = ""
    /// Model Router is on: modelLabel says "Model Router", routedLabel the model it last chose.
    var router = false
    var routedLabel = ""
    /// The effort it thinks at (low … max), when the Mac says (2026-11-11); "" from an older Mac.
    var effort = ""
    var live = ""
    var todos: [Todo] = []
    /// Its background jobs, oldest first (a Mac before 2026-11-11 sends none).
    var background: [Job] = []
    var cards: [PhoneCard] = []
    var copy: Copy?
    var next = 0
    var seen = 0
    var v = ""
    var entries: [PhoneEntry] = []
    var changed: [PhoneEntry] = []
    var more = false
    /// An answer to tail (the newest entries) or to an older page: the first entry it holds
    /// while older ones are left on the Mac, else 0. nil from a Mac that doesn't know tail
    /// (it sent the oldest page instead, as it always did).
    var before: Int?
    /// The messages that wait for the session to take them (the first few), and how many wait
    /// in all; why they wait while something holds them; its Claude account and every account's
    /// use (nil: no Claude account runs it). A Mac before 2026-11-20 sends none of them.
    var queue: [Queued] = []
    var queued = 0
    var hold: PhoneHold?
    var claude: PhoneClaude?

    init(id: Int) { self.id = id }

    private enum Key: String, CodingKey {
        case id, title, project, status, doing, mode, model, live, todos, background, cards, copy, next, seen, v, entries, changed, more, before
        case queue, queued, hold, claude
        case effort
        case modeLabel = "mode_label"
        case modelLabel = "model_label"
        case router
        case routedLabel = "routed_label"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard let id = c.integer(.id) else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "view without an id"))
        }
        self.id = id
        title = c.text(.title) ?? ""
        project = c.text(.project) ?? ""
        status = c.object(CodeStatus.self, .status) ?? .unknown
        doing = c.text(.doing) ?? ""
        mode = c.text(.mode) ?? "ask"
        modeLabel = c.text(.modeLabel) ?? CodeModes.name(mode)
        model = c.text(.model) ?? ""
        modelLabel = ModelMenu.friendly(c.text(.modelLabel) ?? model, ref: model)
        router = c.flag(.router) ?? (model == ModelMenu.routerRef)
        routedLabel = c.text(.routedLabel) ?? ""
        effort = c.text(.effort) ?? ""
        live = c.text(.live) ?? ""
        todos = c.list(Todo.self, .todos)
        background = c.list(Job.self, .background)
        cards = c.list(PhoneCard.self, .cards)
        copy = c.object(Copy.self, .copy)
        next = c.integer(.next) ?? 0
        seen = c.integer(.seen) ?? 0
        v = c.text(.v) ?? ""
        entries = c.list(PhoneEntry.self, .entries)
        changed = c.list(PhoneEntry.self, .changed)
        more = c.flag(.more) ?? false
        before = c.integer(.before)
        queue = c.list(Queued.self, .queue)
        queued = max(queue.count, c.integer(.queued) ?? 0)
        hold = c.object(PhoneHold.self, .hold)
        claude = c.object(PhoneClaude.self, .claude)
    }
}

/// GET /changes: the Changes pane's payload (code_hunks.payload).
struct PhoneChanges: Equatable, Sendable, Decodable {
    struct Hunk: Identifiable, Equatable, Sendable, Decodable {
        var id: String
        var n: Int
        var newStart: Int
        var oldStart: Int
        let header: String
        var lines: [Line]
        var kept: Bool
        var cut: Int
        /// How many lines of the new file it spans (its kept and added lines, cut ones too):
        /// where the unchanged lines after it begin.
        var newCount: Int
        /// The function or class git named for it ("share"), "" when none.
        let place: String
        /// What its header says it's in: git's own context line ("async function share(chat)"),
        /// without a trailing "{", else the name git found, else nothing. (Worked out once and
        /// kept: a row that shows it then holds the same string each time, see ChangesSharing.)
        private(set) var title: String

        init(id: String, n: Int, newStart: Int = 1, oldStart: Int = 1, header: String = "", lines: [Line], kept: Bool = false, cut: Int = 0,
             newCount: Int? = nil, place: String = "") {
            self.id = id
            self.n = n
            self.newStart = newStart
            self.oldStart = oldStart
            self.header = header
            self.lines = lines
            self.kept = kept
            self.cut = cut
            self.newCount = newCount ?? lines.filter { $0.kind != .removed }.count
            self.place = place
            title = Self.title(header: header, place: place)
        }

        private enum Key: String, CodingKey {
            case id, n, header, lines, kept, cut
            case newStart = "new_start"
            case oldStart = "old_start"
            case newCount = "new_count"
            case place = "where"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.text(.id), !id.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "hunk without an id"))
            }
            self.id = id
            n = c.integer(.n) ?? 0
            newStart = c.integer(.newStart) ?? 1
            oldStart = c.integer(.oldStart) ?? 1
            header = c.text(.header) ?? ""
            kept = c.flag(.kept) ?? false
            cut = c.integer(.cut) ?? 0
            place = c.text(.place) ?? ""
            let raw = ((try? c.decodeIfPresent([[String]].self, forKey: .lines)) ?? nil) ?? []
            lines = Line.number(raw, oldStart: oldStart, newStart: newStart)
            newCount = c.integer(.newCount) ?? lines.filter { $0.kind != .removed }.count
            title = Self.title(header: header, place: place)
        }

        /// The new file's line just after it: where the unchanged lines that follow begin.
        var newEnd: Int { newStart + newCount }

        static func title(header: String, place: String) -> String {
            var text = header.trimmingCharacters(in: .whitespaces)
            if text.hasSuffix("{") { text = String(text.dropLast()).trimmingCharacters(in: .whitespaces) }
            return text.isEmpty ? place : text
        }

        /// Takes `was`'s storage for what it shows that's the same (its id, title and lines),
        /// for ChangesSharing: a change kept or not is the same change.
        mutating func share(with was: Hunk) {
            if id == was.id { id = was.id }
            if title == was.title { title = was.title }
            if lines == was.lines { lines = was.lines }
        }
    }

    /// One line of a hunk, with the line number it has in the file (new for kept and added
    /// lines, old for removed ones): where a comment goes.
    struct Line: Identifiable, Equatable, Hashable, Sendable {
        enum Kind: Sendable { case added, removed, context }
        var index: Int
        var kind: Kind
        var text: String
        var number: Int
        var id: Int { index }

        static func number(_ raw: [[String]], oldStart: Int, newStart: Int) -> [Line] {
            var old = oldStart
            var new = newStart
            var out: [Line] = []
            for (index, pair) in raw.enumerated() {
                guard let tag = pair.first else { continue }
                let text = pair.count > 1 ? pair[1] : ""
                switch tag {
                case "+":
                    out.append(Line(index: index, kind: .added, text: text, number: new))
                    new += 1
                case "-":
                    out.append(Line(index: index, kind: .removed, text: text, number: old))
                    old += 1
                case "\\":
                    continue
                default:
                    out.append(Line(index: index, kind: .context, text: text, number: new))
                    old += 1
                    new += 1
                }
            }
            return out
        }
    }

    struct File: Identifiable, Equatable, Sendable, Decodable {
        // (Its flags last: a page holds a file, and iOS compares a view's values in memory,
        // padding and all, so the gap after two flags made every page look new; see FilePage.)
        var path: String
        var status: String
        var added: Int
        var removed: Int
        var hunks: [Hunk]
        var binary: Bool
        var sensitive: Bool
        var omitted: Bool
        var id: String { path }

        init(path: String, status: String = "M", added: Int, removed: Int, hunks: [Hunk], binary: Bool = false, sensitive: Bool = false, omitted: Bool = false) {
            self.path = path
            self.status = status
            self.added = added
            self.removed = removed
            self.hunks = hunks
            self.binary = binary
            self.sensitive = sensitive
            self.omitted = omitted
        }

        private enum Key: String, CodingKey { case path, status, binary, sensitive, added, removed, omitted, hunks }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let path = c.text(.path), !path.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "file without a path"))
            }
            self.path = path
            status = c.text(.status) ?? ""
            binary = c.flag(.binary) ?? false
            sensitive = c.flag(.sensitive) ?? false
            added = c.integer(.added) ?? 0
            removed = c.integer(.removed) ?? 0
            omitted = c.flag(.omitted) ?? false
            hunks = c.list(Hunk.self, .hunks)
        }

        /// A file the change made (git's A, or one it doesn't track yet).
        var isNew: Bool { status == "A" || status == "?" }
        /// "share.js"
        var name: String { (path as NSString).lastPathComponent }
        /// "web/chat" ("" at the top of the project).
        var folder: String { (path as NSString).deletingLastPathComponent }
        /// Its changes not yet kept (reviewed).
        var toReview: Int { hunks.filter { !$0.kept }.count }
        /// Every change in it kept: reviewed (a file the Mac lists without its lines has
        /// nothing to keep, so it never counts as reviewed).
        var reviewed: Bool { !hunks.isEmpty && toReview == 0 }
    }

    var id: Int
    var view = "session"
    var git = true
    var files: [File] = []
    var totalFiles = 0
    var totalHunks = 0
    var totalAdded = 0
    var totalRemoved = 0

    init(id: Int, view: String = "session", files: [File]) {
        self.id = id
        self.view = view
        self.files = files
        totalFiles = files.count
        totalHunks = files.reduce(0) { $0 + $1.hunks.count }
        totalAdded = files.reduce(0) { $0 + $1.added }
        totalRemoved = files.reduce(0) { $0 + $1.removed }
    }

    private enum Key: String, CodingKey { case id, view, git, files, totals }
    private enum TotalsKey: String, CodingKey { case files, hunks, added, removed }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        id = c.integer(.id) ?? 0
        view = c.text(.view) ?? "session"
        git = c.flag(.git) ?? true
        files = c.list(File.self, .files)
        let t = try? c.nestedContainer(keyedBy: TotalsKey.self, forKey: .totals)
        totalFiles = t?.integer(.files) ?? files.count
        totalHunks = t?.integer(.hunks) ?? files.reduce(0) { $0 + $1.hunks.count }
        totalAdded = t?.integer(.added) ?? files.reduce(0) { $0 + $1.added }
        totalRemoved = t?.integer(.removed) ?? files.reduce(0) { $0 + $1.removed }
    }

    /// Every hunk not yet kept: what Undo all puts back.
    var unkeptHunks: [String] { files.flatMap(\.hunks).filter { !$0.kept }.map(\.id) }
}

/// GET /changes?path=…: one file of a view, with its lines, that the whole view listed
/// without them (too many lines for one answer: File.omitted).
struct PhoneChangedFile: Equatable, Sendable, Decodable {
    var file: PhoneChanges.File?
    private enum Key: String, CodingKey { case file }

    init(file: PhoneChanges.File?) { self.file = file }

    init(from decoder: Decoder) throws {
        file = try decoder.container(keyedBy: Key.self).object(PhoneChanges.File.self, .file)
    }
}

/// POST /commit's answer: committed (or a message written, with write), what the Mac said,
/// and whether it's waiting on a card first (possible secrets).
struct PhoneCommitResult: Equatable, Sendable, Decodable {
    var ok: Bool
    var said: String
    var message: String
    var waiting: Bool

    init(ok: Bool, said: String = "", message: String = "", waiting: Bool = false) {
        self.ok = ok
        self.said = said
        self.message = message
        self.waiting = waiting
    }

    private enum Key: String, CodingKey { case ok, said, message, waiting }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        ok = c.flag(.ok) ?? false
        said = c.text(.said) ?? ""
        message = c.text(.message) ?? ""
        waiting = c.flag(.waiting) ?? false
    }
}

/// POST /hunk's answer.
struct PhoneHunkResult: Equatable, Sendable, Decodable {
    var ok: Bool
    var said: String
    var changes: PhoneChanges?

    private enum Key: String, CodingKey { case ok, said, changes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        ok = c.flag(.ok) ?? false
        said = c.text(.said) ?? ""
        changes = c.object(PhoneChanges.self, .changes)
    }
}

/// A line comment, as the window's Changes pane sends them.
struct PhoneComment: Equatable, Sendable {
    var path: String
    var line: Int
    /// "o" for a removed line.
    var side: String?
    var excerpt: String
    var text: String

    var json: JSONValue {
        .object(dropping: ["path": .string(path), "line": .int(line), "side": side.map { .string($0) },
                           "excerpt": .string(String(excerpt.prefix(300))), "text": .string(text)])
    }
}

/// One turn's receipt (code_receipts): the proof card's parts the phone shows.
struct PhoneReceipt: Identifiable, Equatable, Sendable, Decodable {
    struct Row: Equatable, Hashable, Sendable {
        enum Mark: Sendable { case good, warn, bad }
        var mark: Mark
        var text: String
    }

    var i: Int
    var text: String
    var risk: String
    var why: String
    var fileCount: Int
    var rows: [Row]
    /// What the turn cost in dollars and how long it took in seconds (code_receipts' cost and
    /// elapsed); nil when the receipt doesn't say (0 is "not known" there too).
    var cost: Double?
    var seconds: Int?
    /// The lines its files gained and lost in the turn (a Mac from 2026-11-11 on), for the
    /// turn's files chip ("4 files +42 −7").
    var added: Int?
    var removed: Int?
    /// The entry that ended its turn: the turn it belongs to, even when the owner's next
    /// message came in while it was being written.
    var after: Int?
    /// The turn's model by name ("Claude Opus 5.5"; "" from a Mac that doesn't say).
    var model: String
    var id: Int { i }

    init(i: Int, text: String = "", risk: String, why: String, fileCount: Int, rows: [Row],
         cost: Double? = nil, seconds: Int? = nil, added: Int? = nil, removed: Int? = nil, after: Int? = nil, model: String = "") {
        self.i = i
        self.text = text
        self.risk = risk
        self.why = why
        self.fileCount = fileCount
        self.rows = rows
        self.cost = cost
        self.seconds = seconds
        self.added = added
        self.removed = removed
        self.after = after
        self.model = model
    }

    private enum Key: String, CodingKey { case i, text, receipt, after }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        i = c.integer(.i) ?? 0
        text = c.text(.text) ?? ""
        let r = c.object(JSONValue.self, .receipt) ?? [:]
        risk = r["risk"]?.stringValue ?? "low"
        why = r["why"]?.stringValue ?? ""
        fileCount = r["file_count"]?.intValue ?? (r["files"]?.arrayValue?.count ?? 0)
        rows = Self.rows(r)
        cost = r["cost"]?.doubleValue.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
        seconds = r["elapsed"]?.intValue.flatMap { $0 > 0 ? $0 : nil }
        added = r["added"]?.intValue.flatMap { $0 >= 0 ? $0 : nil }
        removed = r["removed"]?.intValue.flatMap { $0 >= 0 ? $0 : nil }
        after = c.integer(.after)
        // (Model Router's pick names the model a routed turn ran on)
        model = r["model"]?.stringValue ?? r["routed"]?["label"]?.stringValue ?? ""
    }

    /// The quiet line under the grid (iPhone redesign 6A): "6 min · $0.38 · Opus 5.5", each
    /// part only when the Mac said it; "" when it said none.
    var meta: String {
        var parts: [String] = []
        if let seconds { parts.append(Self.duration(seconds)) }
        if let cost { parts.append(Money.text(cost)) }
        let name = model.hasPrefix("Claude ") ? String(model.dropFirst("Claude ".count)) : model
        if !name.isEmpty { parts.append(name) }
        return parts.joined(separator: " · ")
    }

    /// "40 s", "6 min", "1 h 5 min".
    static func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) s" }
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// The grid: tests, test integrity, the check, its own check, security, guardrails,
    /// assumptions, requirements, in that order, each only when the receipt has it.
    static func rows(_ r: JSONValue) -> [Row] {
        var rows: [Row] = []
        if let t = r["tests"], t != .null {
            let state = t["state"]?.stringValue ?? ""
            let passed = t["passed_count"]?.intValue ?? 0
            let failed = t["failed_count"]?.intValue ?? 0
            switch state {
            case "passed": rows.append(Row(mark: .good, text: passed > 0 ? "\(passed) tests passed" : "Tests passed"))
            case "failed": rows.append(Row(mark: .bad, text: failed > 0 ? "\(failed) tests failed" : "Tests failed"))
            case "stale": rows.append(Row(mark: .warn, text: "Tests ran before its last edits"))
            case "cancelled": rows.append(Row(mark: .warn, text: "Tests didn’t finish"))
            case "refused": rows.append(Row(mark: .warn, text: "Tests not run"))
            default: rows.append(Row(mark: .warn, text: "Tests ran"))
            }
        } else {
            rows.append(Row(mark: .warn, text: "No tests run"))
        }
        if let lines = r["integrity"]?["lines"]?.arrayValue, let first = lines.first?["text"]?.stringValue, !first.isEmpty {
            let weakened = r["tests"]?["trusted"]?.boolValue == false
            rows.append(Row(mark: weakened ? .bad : .good, text: first))
        }
        if let check = r["check"], check != .null {
            let problems = check["status"]?.stringValue == "problems"
            rows.append(Row(mark: problems ? .bad : .good, text: problems ? "Check found problems" : "Checked after the turn"))
        }
        if let own = r["selfcheck"], own != .null {
            let verdict = own["verdict"]?.stringValue ?? ""
            rows.append(Row(mark: verdict == "pass" ? .good : verdict == "fail" ? .bad : .warn,
                            text: own["headline"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? "Checked itself"))
        }
        if let security = r["security"], security != .null {
            let found = security["findings"]?.arrayValue?.count ?? security["found"]?.intValue ?? 0
            rows.append(Row(mark: found == 0 ? .good : .bad, text: found == 0 ? "Security scan clean" : "\(found) security finding\(found == 1 ? "" : "s")"))
        }
        if let guards = r["guardrails"]?.arrayValue, !guards.isEmpty {
            let blocked = guards.filter { $0["action"]?.stringValue == "blocked" }.count
            rows.append(Row(mark: blocked > 0 ? .warn : .good, text: blocked > 0 ? "Guardrails blocked \(blocked)" : "Guardrails held"))
        }
        if let guessed = r["assumptions"]?.arrayValue, !guessed.isEmpty {
            let high = guessed.filter { $0["risk"]?.stringValue == "high" }.count
            rows.append(Row(mark: high > 0 ? .bad : .warn, text: "\(guessed.count) assumption\(guessed.count == 1 ? "" : "s")" + (high > 0 ? " (\(high) high risk)" : "")))
        }
        if let reqs = r["requirements"]?.arrayValue, !reqs.isEmpty {
            let met = reqs.filter { $0["status"]?.stringValue == "met" }.count
            rows.append(Row(mark: met == reqs.count ? .good : .warn, text: "Requirements met \(met) of \(reqs.count)"))
        }
        return rows
    }

    var riskLabel: String {
        switch risk {
        case "high": "High risk"
        case "medium": "Medium risk"
        default: "Low risk"
        }
    }
}

struct PhoneReceipts: Equatable, Sendable, Decodable {
    var receipts: [PhoneReceipt]
    private enum Key: String, CodingKey { case receipts }

    init(receipts: [PhoneReceipt]) { self.receipts = receipts }

    init(from decoder: Decoder) throws {
        receipts = try decoder.container(keyedBy: Key.self).list(PhoneReceipt.self, .receipts)
    }
}

/// GET /todos: a to-do card.
struct PhoneTodoCard: Identifiable, Equatable, Sendable, Decodable {
    var id: String
    var project: String
    var title: String
    var prompt: String
    var model: String
    var mode: String
    var state: String
    var taskID: Int?
    var untrusted: Bool

    init(id: String, project: String, title: String, prompt: String = "", model: String = "", mode: String = "", state: String = "todo", taskID: Int? = nil, untrusted: Bool = false) {
        self.id = id
        self.project = project
        self.title = title
        self.prompt = prompt
        self.model = model
        self.mode = mode
        self.state = state
        self.taskID = taskID
        self.untrusted = untrusted
    }

    private enum Key: String, CodingKey {
        case id, project, title, prompt, model, mode, state, untrusted
        case taskID = "task_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard let id = c.text(.id), !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "card without an id"))
        }
        self.id = id
        project = c.text(.project) ?? ""
        title = c.text(.title) ?? ""
        prompt = c.text(.prompt) ?? ""
        model = c.text(.model) ?? ""
        mode = c.text(.mode) ?? ""
        state = c.text(.state) ?? "todo"
        taskID = c.integer(.taskID)
        untrusted = c.flag(.untrusted) ?? false
    }

    var waiting: Bool { state == "todo" || state == "failed" }
    /// Auto and Bypass start on the Mac only.
    var startsOnMacOnly: Bool { mode == "auto" || mode == "smart" }

    var stateLabel: String {
        switch state {
        case "todo": "To do"
        case "queued": "Queued"
        case "running": "Running"
        case "started": "Started"
        case "done": "Done"
        case "failed": "Failed"
        default: state.capitalized
        }
    }
}

struct PhoneTodos: Equatable, Sendable, Decodable {
    var cards: [PhoneTodoCard]
    var queues: JSONValue

    init(cards: [PhoneTodoCard], queues: JSONValue = [:]) {
        self.cards = cards
        self.queues = queues
    }

    private enum Key: String, CodingKey { case cards, queues }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        cards = c.list(PhoneTodoCard.self, .cards)
        queues = c.object(JSONValue.self, .queues) ?? [:]
    }

    var byProject: [(project: String, cards: [PhoneTodoCard])] {
        var order: [String] = []
        var groups: [String: [PhoneTodoCard]] = [:]
        for card in cards {
            if groups[card.project] == nil { order.append(card.project) }
            groups[card.project, default: []].append(card)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }
}

/// GET /usage: the glance.
struct PhoneUsage: Equatable, Sendable, Decodable {
    struct Day: Equatable, Hashable, Sendable, Decodable {
        var day: String
        var total: Double
        private enum Key: String, CodingKey { case day, total }

        init(day: String, total: Double) {
            self.day = day
            self.total = total
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            day = c.text(.day) ?? ""
            total = c.number(.total) ?? 0
        }
    }

    /// One limit of one subscription. Since 2026-11-12 the Mac sends every provider's (Claude's,
    /// Codex's, …), each with its account, its length and when its numbers were true; a Mac from
    /// before sends Claude's alone, without them.
    struct Window: Equatable, Hashable, Sendable, Decodable {
        var kind: String
        /// 0…100, or nil when only its status is known (Claude Code says "allowed" with no
        /// figure while a limit is under 75 %).
        var percent: Double?
        /// allowed, allowed_warning or rejected (used up), as the provider last said.
        var status: String = "allowed"
        /// When it starts over (nil: not said yet).
        var resetsAt: Date?
        /// When the provider reported it.
        var heard: Date?
        /// It has started over since it was heard (its percent is 0 until the next report).
        var reset = false
        /// Whose limit it is: "Claude", "Codex", … (none from a Mac before 2026-11-12: Claude).
        var provider: String = UsageText.claude
        /// Which of the provider's accounts: an email or a name, as the Mac says it ("" when it
        /// doesn't).
        var account: String = ""
        /// The Mac's own name for it ("5-hour limit", "weekly limit").
        var macLabel: String = ""
        /// How long the window is, in minutes (300: five hours; 10,080: a week), when said.
        var minutes: Int?
        /// When its numbers were true (as_of; a Mac before 2026-11-12 sends heard alone).
        var asOf: Date?
        private enum Key: String, CodingKey { case kind, percent, utilization, status, heard, reset, provider, account, label
            case resetsAt = "resets_at"
            case minutes = "window_minutes"
            case asOf = "as_of"
        }

        init(kind: String, percent: Double?, status: String = "allowed", resetsAt: Date? = nil, heard: Date? = nil,
             reset: Bool = false, provider: String = UsageText.claude, account: String = "", macLabel: String = "",
             minutes: Int? = nil, asOf: Date? = nil) {
            self.kind = kind
            self.percent = percent
            self.status = status
            self.resetsAt = resetsAt
            self.heard = heard
            self.reset = reset
            self.provider = provider
            self.account = account
            self.macLabel = macLabel
            self.minutes = minutes
            self.asOf = asOf
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            kind = c.text(.kind) ?? ""
            percent = c.number(.percent) ?? c.number(.utilization).map { $0 <= 1 ? $0 * 100 : $0 }
            if let figure = percent, !figure.isFinite { percent = nil }
            status = c.text(.status) ?? "allowed"
            resetsAt = c.number(.resetsAt).flatMap { $0 > 0 ? LooseDate.epoch($0) : nil }
            heard = c.number(.heard).flatMap { $0 > 0 ? LooseDate.epoch($0) : nil }
            reset = c.flag(.reset) ?? false
            provider = c.text(.provider).map(\.trimmed).flatMap { $0.isEmpty ? nil : $0 } ?? UsageText.claude
            account = c.text(.account)?.trimmed ?? ""
            macLabel = c.text(.label)?.trimmed ?? ""
            minutes = c.integer(.minutes).flatMap { $0 > 0 ? $0 : nil }
            asOf = c.date(.asOf)
        }

        /// As the page names it ("5-hour limit", "Weekly limit"): UsageText.name.
        var label: String { UsageText.name(self) }
    }

    /// Today's spending on one model (the Usage page's bars).
    struct ModelCost: Equatable, Hashable, Sendable, Decodable {
        var name: String
        var cost: Double
        private enum Key: String, CodingKey { case name, cost }

        init(name: String, cost: Double) {
            self.name = name
            self.cost = cost
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            name = c.text(.name) ?? ""
            cost = max(0, c.number(.cost) ?? 0)
        }
    }

    /// A session that worked today: what its turns today cost, how long they worked (the
    /// running one so far), its model, and whether it works or waits on the owner now.
    struct SessionCost: Identifiable, Equatable, Hashable, Sendable, Decodable {
        var id: Int
        var title: String
        var project: String = ""
        var model: String = ""
        var cost: Double = 0
        var seconds: Double = 0
        var working = false
        var waiting = false
        private enum Key: String, CodingKey { case id, title, project, model, cost, seconds, working, waiting }

        init(id: Int, title: String, project: String = "", model: String = "", cost: Double = 0, seconds: Double = 0,
             working: Bool = false, waiting: Bool = false) {
            self.id = id
            self.title = title
            self.project = project
            self.model = model
            self.cost = cost
            self.seconds = seconds
            self.working = working
            self.waiting = waiting
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            guard let id = c.integer(.id) else {
                throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "session without an id"))
            }
            self.id = id
            project = c.text(.project) ?? ""
            title = c.text(.title).flatMap { $0.trimmed.isEmpty ? nil : $0 } ?? (project.isEmpty ? "Eden Code" : project)
            model = c.text(.model) ?? ""
            cost = max(0, c.number(.cost) ?? 0)
            seconds = max(0, c.number(.seconds) ?? 0)
            working = c.flag(.working) ?? false
            waiting = c.flag(.waiting) ?? false
        }
    }

    var today: Double = 0
    var dayCap: Double = 0
    var recent: [Day] = []
    var windows: [Window] = []
    /// Today's spending by model, the most first (a Mac before 2026-11-11 sends none).
    var byModel: [ModelCost] = []
    /// The sessions that worked today, the costliest first.
    var sessions: [SessionCost] = []
    /// The Mac says each session's cost (one before 2026-11-11 doesn't: its list is empty
    /// because it can't say, not because none ran).
    var sessionsKnown = true
    /// When Claude Code last reported the plan's windows. (The page said it, "Updated a minute
    /// ago", until build 15: now each limit says how old its own numbers are, once they're
    /// older than 15 minutes: UsageText.asOf.)
    var planHeard: Date?
    /// When this answer came (a working session's time goes on from here).
    var fetched = Date()

    init(today: Double = 0, dayCap: Double = 0, recent: [Day] = [], windows: [Window] = [], byModel: [ModelCost] = [],
         sessions: [SessionCost] = [], sessionsKnown: Bool = true, planHeard: Date? = nil, fetched: Date = Date()) {
        self.today = today
        self.dayCap = dayCap
        self.recent = recent
        self.windows = windows
        self.byModel = byModel
        self.sessions = sessions
        self.sessionsKnown = sessionsKnown
        self.planHeard = planHeard
        self.fetched = fetched
    }

    private enum Key: String, CodingKey { case today, recent, windows, sessions
        case dayCap = "day_cap"
        case byModel = "by_model"
        case planHeard = "plan_heard"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        today = c.number(.today) ?? 0
        dayCap = c.number(.dayCap) ?? 0
        recent = c.list(Day.self, .recent)
        windows = c.list(Window.self, .windows)
        byModel = c.list(ModelCost.self, .byModel).filter { $0.cost > 0 && !$0.name.isEmpty }
        sessions = c.list(SessionCost.self, .sessions)
        sessionsKnown = c.contains(.sessions)
        planHeard = c.number(.planHeard).flatMap { $0 > 0 ? LooseDate.epoch($0) : nil }
            ?? windows.compactMap(\.heard).max()
        fetched = Date()
    }

    /// Equal when what it says is: a fresh answer with the same numbers redraws nothing.
    static func == (a: PhoneUsage, b: PhoneUsage) -> Bool {
        a.today == b.today && a.dayCap == b.dayCap && a.recent == b.recent && a.windows == b.windows
            && a.byModel == b.byModel && a.sessions == b.sessions && a.sessionsKnown == b.sessionsKnown
            && a.planHeard == b.planHeard
    }

    /// The iPad's Queue tile: Claude's 5-hour limit (its first account's), else any 5-hour one.
    var fiveHour: Window? {
        windows.first { $0.kind == "five_hour" && UsageText.isClaude($0.provider) }
            ?? windows.first { $0.kind == "five_hour" || $0.minutes == 300 } ?? windows.first
    }
    var week: Double { recent.reduce(0) { $0 + $1.total } }
}

/// `{ok, said?, id?, steered?}` answers.
struct PhoneOK: Equatable, Sendable, Decodable {
    var ok: Bool
    var said: String
    var id: Int?
    var steered: Bool

    init(ok: Bool, said: String = "", id: Int? = nil, steered: Bool = false) {
        self.ok = ok
        self.said = said
        self.id = id
        self.steered = steered
    }

    private enum Key: String, CodingKey { case ok, said, id, steered }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        ok = c.flag(.ok) ?? true
        said = c.text(.said) ?? ""
        id = c.integer(.id)
        steered = c.flag(.steered) ?? false
    }
}

enum Money {
    static func text(_ dollars: Double) -> String {
        dollars >= 100 ? String(format: "$%.0f", dollars) : String(format: "$%.2f", dollars)
    }
}

/// The model picker's list, as the Mac's model menu lays it out (web/features/code-router.js
/// and app.js): Model Router first (no heading), then Eden chat's providers under their
/// headings in the Mac's order (Anthropic Claude, OpenAI GPT, Google Gemini, Moonshot Kimi),
/// the owner's own models, "On this Mac" last; every row by a name a person reads. The Mac
/// sends those names and headings (_code_phone_routes.models, providers.friendly_name); this
/// also tidies an older Mac's answer, which had raw ids ("kimi-k2.7-code-highspeed") and its
/// providers' own names for headings.
enum ModelMenu {
    static let routerRef = "router"
    static let order = ["Anthropic Claude", "OpenAI GPT", "Google Gemini", "Moonshot Kimi"]
    static let local = "On this Mac"

    struct Section: Identifiable, Equatable {
        var title: String
        var models: [PhoneOptions.Model]
        var id: String { title }
    }

    /// The rows in sections: Model Router's (title ""), the known headings in order, any
    /// other heading as it came, On this Mac last. Empty sections are left out.
    static func sections(_ models: [PhoneOptions.Model]) -> [Section] {
        var titles: [String] = []
        var rows: [String: [PhoneOptions.Model]] = [:]
        for model in models {
            let title = model.router ? "" : heading(model)
            if rows[title] == nil { titles.append(title) }
            rows[title, default: []].append(model)
        }
        func rank(_ title: String) -> Int {
            if title.isEmpty { return 0 }
            if let known = order.firstIndex(of: title) { return 1 + known }
            return title == local ? 100 : 50
        }
        return titles.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map { Section(title: $0.element, models: rows[$0.element] ?? []) }
    }

    /// A row's heading: the Mac's when it's one of the menu's, else the provider its model
    /// belongs to, by the model's name ("Claude", "Kimi K2.6" -> Anthropic Claude, Moonshot Kimi).
    static func heading(_ model: PhoneOptions.Model) -> String {
        let group = model.group.trimmingCharacters(in: .whitespaces)
        if order.contains(group) || group == local { return group }
        let words = "\(group) \(model.name) \(model.ref)".lowercased()
        if words.contains("claude") || words.contains("anthropic") || ["opus", "sonnet", "haiku", "fable"].contains(where: words.contains) {
            return order[0]
        }
        if words.contains("gpt") || words.contains("openai") { return order[1] }
        if words.contains("gemini") || words.contains("google") { return order[2] }
        if words.contains("kimi") || words.contains("moonshot") { return order[3] }
        if ["ollama", "lm studio", "local"].contains(where: words.contains) { return local }
        return group.isEmpty ? "Your models" : group
    }

    /// A model in the new-session bar's small label: "Opus 5.5" for Claude Opus 5.5 (the
    /// label sits beside the project chip); others as they are.
    static func short(_ name: String) -> String {
        name.hasPrefix("Claude ") && name.count > 7 ? String(name.dropFirst(7)) : name
    }

    /// The row the session is on: by ref (Model Router's is "router"), else by name.
    static func current(_ models: [PhoneOptions.Model], ref: String, label: String) -> PhoneOptions.Model? {
        models.first { !ref.isEmpty && $0.ref == ref } ?? models.first { !label.isEmpty && $0.name == label }
    }

    /// A name to read where the Mac sent an id: "kimi-k2.7-code-highspeed" is "Kimi K2.7
    /// Code Highspeed", "gpt-oss:20b" "GPT-OSS 20B"; a name with a space or a capital stays.
    /// "kimi-k2.6 · Moonshot" (the Mac's own-model title) keeps its provider after the dot.
    static func friendly(_ name: String, ref: String = "") -> String {
        let text = name.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return text }
        if let dot = text.range(of: " · ") {
            return friendly(String(text[..<dot.lowerBound])) + text[dot.lowerBound...]
        }
        if text.contains(" ") || text.contains(where: \.isUppercase) { return text }
        let brands = ["gpt": "GPT", "claude": "Claude", "gemini": "Gemini", "kimi": "Kimi", "llama": "Llama", "qwen": "Qwen",
                      "mistral": "Mistral", "deepseek": "DeepSeek", "glm": "GLM", "grok": "Grok", "oss": "OSS", "gemma": "Gemma"]
        let last = text.split(separator: "/").last.map(String.init) ?? text
        let words = last.split(whereSeparator: { "-_: ".contains($0) }).map { word -> String in
            let low = word.lowercased()
            if let brand = brands[low] { return brand }
            if low.range(of: #"^\d+(\.\d+)?[bkm]$"#, options: .regularExpression) != nil { return low.uppercased() }
            return low.prefix(1).uppercased() + low.dropFirst()
        }
        let joined = words.joined(separator: " ")
        // "GPT 6.1" as its makers write it: GPT-6.1 (and GPT-OSS).
        return joined.replacingOccurrences(of: #"\bGPT (?=\d|OSS)"#, with: "GPT-", options: .regularExpression)
    }
}
