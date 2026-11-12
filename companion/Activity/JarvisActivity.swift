import ActivityKit
import Foundation

/// A Live Activity for something the Mac is doing for you: an Eden Code session working or
/// waiting on you, a conversation held for you (a delegation), a call, a video summary.
/// The Mac updates it by push (apns-push-type: liveactivity) with the content state below,
/// and ends it with `event: "end"`.
struct JarvisActivityAttributes: ActivityAttributes {
    /// The companion contract's content state: `{title, status, detail, progress?, needsYou,
    /// updatedAt}` (updatedAt in epoch seconds), and for an Eden Code session (the iPhone
    /// redesign's Lock Screen, 2026-11-11: Eden Code's companion_live) what its card shows:
    /// `startedAt` (when its turn began), `done`/`total` (its to-dos), `model`, `cost` (the
    /// turn's so far), `ask` (the card that waits: its id, yes and no), `receipt` (how the
    /// turn ended), and the owner's own words (`words` in plain, from the app itself, or
    /// `sealed` for this phone, from a push). Read leniently: a missing field falls back
    /// rather than failing the update.
    struct ContentState: Codable, Hashable {
        /// A card waiting on the owner, as the Lock Screen answers it.
        struct Ask: Codable, Hashable {
            var id: String
            /// The Mac's own line: "Can I run a command?".
            var line: String
            /// The one-time yes Allow sends; nil when Allow can't be given here (only the Mac
            /// may, or it isn't a yes-or-no: the app opens instead).
            var allow: String?
            /// The no Deny sends.
            var deny: String?
            /// Only the Mac may say yes (Touch ID there, a risky step).
            var macOnly: Bool
            /// The app asks Face ID before this yes (a command to run).
            var faceID: Bool

            init(id: String, line: String, allow: String? = nil, deny: String? = nil, macOnly: Bool = false, faceID: Bool = false) {
                self.id = id
                self.line = line
                self.allow = allow
                self.deny = deny
                self.macOnly = macOnly
                self.faceID = faceID
            }

            private enum Key: String, CodingKey { case id, line, allow, deny, macOnly, faceID }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Key.self)
                guard let id = c.text(.id), !id.isEmpty else {
                    throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "an ask without an id"))
                }
                self.init(id: id, line: c.text(.line) ?? "", allow: c.text(.allow).flatMap { $0.isEmpty ? nil : $0 },
                          deny: c.text(.deny).flatMap { $0.isEmpty ? nil : $0 }, macOnly: c.flag(.macOnly) ?? false,
                          faceID: c.flag(.faceID) ?? false)
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: Key.self)
                try c.encode(id, forKey: .id)
                try c.encode(line, forKey: .line)
                try c.encodeIfPresent(allow, forKey: .allow)
                try c.encodeIfPresent(deny, forKey: .deny)
                if macOnly { try c.encode(true, forKey: .macOnly) }
                if faceID { try c.encode(true, forKey: .faceID) }
            }
        }

        /// How the turn ended: its tests in words, files changed, how long it took, its cost,
        /// and when it ended (epoch seconds: the Lock Screen's "25 min ago").
        struct Receipt: Codable, Hashable {
            /// "done", "stopped" or "failed".
            var outcome: String
            var tests: String
            var files: Int
            var seconds: Int
            var cost: Double
            var at: Double?

            init(outcome: String = "done", tests: String = "", files: Int = 0, seconds: Int = 0, cost: Double = 0, at: Double? = nil) {
                self.outcome = outcome
                self.tests = tests
                self.files = files
                self.seconds = seconds
                self.cost = cost
                self.at = at
            }

            private enum Key: String, CodingKey { case outcome, tests, files, seconds, cost, at }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Key.self)
                self.init(outcome: c.text(.outcome) ?? "done", tests: c.text(.tests) ?? "", files: max(0, c.integer(.files) ?? 0),
                          seconds: max(0, c.integer(.seconds) ?? 0), cost: max(0, c.number(.cost) ?? 0),
                          at: c.number(.at).flatMap { $0 > 0 ? $0 : nil })
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: Key.self)
                try c.encode(outcome, forKey: .outcome)
                if !tests.isEmpty { try c.encode(tests, forKey: .tests) }
                try c.encode(files, forKey: .files)
                if seconds > 0 { try c.encode(seconds, forKey: .seconds) }
                if cost > 0 { try c.encode(cost, forKey: .cost) }
                try c.encodeIfPresent(at, forKey: .at)
            }
        }

        /// The owner's own words: the session's title, the step as it is, the ask's own line,
        /// the command it asks to run (t, s, q, c, as the Mac seals them).
        struct Words: Codable, Hashable {
            var title: String
            var step: String
            var question: String
            var command: String

            init(title: String = "", step: String = "", question: String = "", command: String = "") {
                self.title = title
                self.step = step
                self.question = question
                self.command = command
            }

            private enum Key: String, CodingKey { case title = "t", step = "s", question = "q", command = "c" }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Key.self)
                self.init(title: c.text(.title) ?? "", step: c.text(.step) ?? "", question: c.text(.question) ?? "", command: c.text(.command) ?? "")
            }

            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: Key.self)
                for (key, value) in [(Key.title, title), (.step, step), (.question, question), (.command, command)] where !value.isEmpty {
                    try c.encode(value, forKey: key)
                }
            }

            var isEmpty: Bool { title.isEmpty && step.isEmpty && question.isEmpty && command.isEmpty }
        }

        var title: String
        var status: String
        var detail: String
        /// 0...1 when known; the Mac leaves it out otherwise.
        var progress: Double?
        var needsYou: Bool
        /// Epoch seconds.
        var updatedAt: Double
        /// Epoch seconds the turn began (its time counts up from here).
        var startedAt: Double?
        var done: Int?
        var total: Int?
        var model: String?
        /// USD the turn has cost so far.
        var cost: Double?
        var ask: Ask?
        var receipt: Receipt?
        /// The owner's words in plain (the app's own updates, never a push).
        var words: Words?
        /// The owner's words sealed for this phone (a push): EdenCodeCommon/Sealed.swift opens them.
        var sealed: String?

        init(title: String, status: String, detail: String = "", progress: Double? = nil, needsYou: Bool = false, updatedAt: Double,
             startedAt: Double? = nil, done: Int? = nil, total: Int? = nil, model: String? = nil, cost: Double? = nil,
             ask: Ask? = nil, receipt: Receipt? = nil, words: Words? = nil, sealed: String? = nil) {
            self.title = title
            self.status = status
            self.detail = detail
            self.progress = progress.map { min(1, max(0, $0)) }
            self.needsYou = needsYou
            self.updatedAt = updatedAt
            self.startedAt = startedAt
            self.done = done
            self.total = total
            self.model = model
            self.cost = cost
            self.ask = ask
            self.receipt = receipt
            self.words = words
            self.sealed = sealed
        }

        private enum Key: String, CodingKey {
            case title, status, detail, progress, needsYou, updatedAt
            case startedAt, done, total, model, cost, ask, receipt, words, sealed
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            self.init(
                title: c.text(.title) ?? "Eden",
                status: c.text(.status) ?? "",
                detail: c.text(.detail) ?? "",
                progress: c.number(.progress),
                needsYou: c.flag(.needsYou) ?? false,
                updatedAt: c.number(.updatedAt) ?? Date().timeIntervalSince1970,
                startedAt: c.number(.startedAt),
                done: c.integer(.done),
                total: c.integer(.total),
                model: c.text(.model).flatMap { $0.isEmpty ? nil : $0 },
                cost: c.number(.cost),
                ask: c.object(Ask.self, .ask),
                receipt: c.object(Receipt.self, .receipt),
                words: c.object(Words.self, .words).flatMap { $0.isEmpty ? nil : $0 },
                sealed: c.text(.sealed).flatMap { $0.isEmpty ? nil : $0 }
            )
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            try c.encode(title, forKey: .title)
            try c.encode(status, forKey: .status)
            try c.encode(detail, forKey: .detail)
            try c.encodeIfPresent(progress, forKey: .progress)
            try c.encode(needsYou, forKey: .needsYou)
            try c.encode(updatedAt, forKey: .updatedAt)
            try c.encodeIfPresent(startedAt, forKey: .startedAt)
            try c.encodeIfPresent(done, forKey: .done)
            try c.encodeIfPresent(total, forKey: .total)
            try c.encodeIfPresent(model, forKey: .model)
            try c.encodeIfPresent(cost, forKey: .cost)
            try c.encodeIfPresent(ask, forKey: .ask)
            try c.encodeIfPresent(receipt, forKey: .receipt)
            try c.encodeIfPresent(words, forKey: .words)
            try c.encodeIfPresent(sealed, forKey: .sealed)
        }

        var updated: Date { Date(timeIntervalSince1970: updatedAt) }

        /// The same as shown, whenever it was made.
        func looksTheSame(as other: ContentState) -> Bool {
            var other = other
            other.updatedAt = updatedAt
            return other == self
        }
    }

    enum Kind: String, Codable, Hashable, CaseIterable {
        case code, delegation, call, video

        var label: String {
            switch self {
            case .code: "Eden Code"
            case .delegation: "Conversation"
            case .call: "Call"
            case .video: "Video summary"
            }
        }

        var symbol: String {
            switch self {
            case .code: "chevron.left.forwardslash.chevron.right"
            case .delegation: "bubble.left.and.bubble.right.fill"
            case .call: "phone.fill"
            case .video: "film.stack"
            }
        }
    }

    var kind: Kind
    var itemID: String

    /// "<kind>:<id>", how the Mac names it (POST /api/live/register).
    var key: String { "\(kind.rawValue):\(itemID)" }

    /// Where tapping it leads.
    var destination: Destination {
        switch kind {
        case .code: Int(itemID).map { .codeSession($0) } ?? .code
        case .delegation: .conversations
        case .call, .video: .home
        }
    }
}

/// What should be showing, worked out from the Mac's state: pure, so it can be tested.
enum LiveActivityPlan {
    typealias Kind = JarvisActivityAttributes.Kind
    typealias Content = JarvisActivityAttributes.ContentState

    struct Item: Equatable {
        var kind: Kind
        var itemID: String
        var content: Content

        var key: String { "\(kind.rawValue):\(itemID)" }
    }

    struct Changes: Equatable {
        var start: [Item] = []
        var update: [Item] = []
        /// Keys to end, with what to show last (nil: gone at once).
        var end: [String: Content?] = [:]
    }

    /// At most this many at once (the system caps each app, and more would be noise).
    static let limit = 3

    /// Eden Code sessions working or waiting on you; conversations still going (when the
    /// list was fetched).
    static func wanted(sessions: [CodeSessionSummary], delegations: [DelegationItem]?, now: Date) -> [Item] {
        let stamp = now.timeIntervalSince1970
        var items = sessions.filter(\.status.isLive).map { session in
            Item(kind: .code, itemID: String(session.id), content: Content(
                title: session.title,
                status: session.status.label,
                detail: session.project,  // "Needs you" is its status already
                needsYou: session.status == .needsYou,
                updatedAt: stamp
            ))
        }
        for delegation in delegations ?? [] where delegation.isOpen {
            items.append(Item(kind: .delegation, itemID: delegation.id, content: Content(
                title: delegation.with,
                status: delegation.statusLabel,
                detail: delegation.goal,
                needsYou: delegation.needsOwner,
                updatedAt: stamp
            )))
        }
        // What needs you first, so it gets a place when there are too many.
        return items.filter(\.content.needsYou) + items.filter { !$0.content.needsYou }
    }

    /// The last word for a session that finished (shown for a while), when the Mac still lists it.
    static func final(for key: String, sessions: [CodeSessionSummary], now: Date) -> Content? {
        guard key.hasPrefix("code:"), let id = Int(key.dropFirst(5)),
              let session = sessions.first(where: { $0.id == id }), !session.status.isLive else { return nil }
        return Content(title: session.title, status: session.status.label, detail: session.project, updatedAt: now.timeIntervalSince1970)
    }

    /// From what's showing (by key) to what should: which to start, update and end. Only the
    /// kinds the state speaks for are ended here (calls and video summaries end by push).
    static func changes(wanted: [Item], existing: [String: Content], managing kinds: Set<Kind>,
                        sessions: [CodeSessionSummary] = [], now: Date = Date(), canStart: Bool = true) -> Changes {
        var changes = Changes()
        let wantedKeys = Set(wanted.map(\.key))
        for (key, _) in existing {
            guard let kind = Kind(rawValue: String(key.prefix { $0 != ":" })), kinds.contains(kind), !wantedKeys.contains(key) else { continue }
            changes.end[key] = final(for: key, sessions: sessions, now: now)
        }
        var showing = existing.count - changes.end.count
        for item in wanted {
            if let current = existing[item.key] {
                if !item.content.looksTheSame(as: current) { changes.update.append(item) }
            } else if canStart, showing < limit {
                changes.start.append(item)
                showing += 1
            }
        }
        return changes
    }

    /// A call or video-summary push: start one, or, for a call already showing, its outcome.
    static func fromPush(_ push: JarvisPush, existing: Set<String>, now: Date = Date()) -> (item: Item, ends: Bool)? {
        let kind: Kind
        switch push.kind {
        case .call: kind = .call
        case .video: kind = .video
        default: return nil
        }
        guard !push.id.isEmpty else { return nil }
        let key = "\(kind.rawValue):\(push.id)"
        let stamp = now.timeIntervalSince1970
        if existing.contains(key) {
            // The Mac doesn't follow a call as it goes: the next push about it is how it went.
            let status = kind == .call ? "Call ended" : "Ready"
            return (Item(kind: kind, itemID: push.id, content: Content(title: push.title.isEmpty ? kind.label : push.title, status: status, detail: push.body, updatedAt: stamp)), true)
        }
        let status = kind == .call ? "On the call" : "Transcribing"
        return (Item(kind: kind, itemID: push.id, content: Content(title: push.title.isEmpty ? kind.label : push.title, status: status, detail: push.body, updatedAt: stamp)), false)
    }
}
