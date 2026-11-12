import Foundation

// Shared by the Eden Code app and its widgets: what a session's Live Activity says, worked
// out from its state, so the Lock Screen, the Dynamic Island and the tests agree.

/// One Eden Code session's Live Activity, as the iPhone redesign's 7 B draws it (2026-11-11):
/// the ask (its line, the exact command, Deny and Allow), the working card (the step, a bar,
/// the time, the model and cost so far, Stop) or the receipt it ends with.
struct LiveCard: Equatable {
    enum Phase: Equatable {
        case asking, working, done
    }

    var phase: Phase
    var session: Int?
    var title: String
    /// "Running tests · 31 of 41".
    var step: String
    var progress: Double?
    var startedAt: Date?
    /// "Opus 5.5 · $1.42 so far".
    var spent: String
    /// The ask: its line ("Run a database migration", else the Mac's "Can I run a command?"),
    /// the command it asks to run, and what Allow and Deny send.
    var question: String
    var command: String
    var askID: String?
    /// Allow answers on the Lock Screen (after Face ID or the passcode). nil: Allow opens the
    /// app instead (only the Mac may allow it, it isn't a yes-or-no, or the command it asks to
    /// run can't be shown here).
    var allow: String?
    var deny: String?
    /// The receipt: "Chat list redesign is done", "18 tests passed · 3 files changed",
    /// "Took 9 min · $0.38".
    var doneTitle: String
    var doneLines: [String]
    var failed: Bool
    /// When the turn ended (the receipt's "25 min ago"): the Mac's own time, else the last
    /// update's.
    var finishedAt: Date?

    /// edencode://session/<id>: where tapping it leads (the full ask, with Reply instead and
    /// Always, is there).
    var url: URL {
        session.flatMap { URL(string: "edencode://session/\($0)") } ?? URL(string: "edencode://sessions")!
    }

    init(_ state: JarvisActivityAttributes.ContentState, session: Int?, words: JarvisActivityAttributes.ContentState.Words?) {
        self.session = session
        let own = words ?? .init()
        title = own.title.isEmpty ? state.title : own.title
        if state.receipt != nil {
            phase = .done
        } else if state.needsYou {
            phase = .asking
        } else {
            phase = .working
        }
        var step = own.step.isEmpty ? state.detail : own.step
        if step.isEmpty { step = state.status }
        if let done = state.done, let total = state.total, total > 0 {
            step += " · \(done) of \(total)"
        }
        self.step = step
        progress = state.progress ?? state.total.flatMap { total in total > 0 ? state.done.map { Double($0) / Double(total) } : nil }
        startedAt = state.startedAt.map { Date(timeIntervalSince1970: $0) }
        spent = Self.spent(model: state.model, cost: state.cost)
        let ask = state.ask
        question = own.question.isEmpty ? (ask?.line ?? "") : own.question
        command = own.command
        askID = ask?.id
        deny = ask?.deny
        // Allow on the Lock Screen only for a plain yes whose command is in view: what it
        // allows is never hidden behind the button.
        if let ask, let yes = ask.allow, !ask.macOnly, !(ask.faceID && own.command.isEmpty) {
            allow = yes
        } else {
            allow = nil
        }
        let receipt = state.receipt ?? .init()
        failed = receipt.outcome == "failed"
        doneTitle = Self.doneTitle(own.title, outcome: receipt.outcome)
        doneLines = Self.receiptLines(receipt).filter { !$0.isEmpty }
        finishedAt = state.receipt.map { Date(timeIntervalSince1970: $0.at ?? state.updatedAt) }
    }

    static func spent(model: String?, cost: Double?) -> String {
        var parts: [String] = []
        if let model, !model.isEmpty { parts.append(model) }
        if let cost, cost > 0 { parts.append(String(format: "$%.2f so far", cost)) }
        return parts.joined(separator: " · ")
    }

    static func doneTitle(_ title: String, outcome: String) -> String {
        switch (title.isEmpty, outcome) {
        case (false, "failed"): "\(title) failed"
        case (false, "stopped"): "\(title) stopped"
        case (false, _): "\(title) is done"
        case (true, "failed"): "Eden Code failed"
        case (true, "stopped"): "Eden Code stopped"
        case (true, _): "Eden Code finished"
        }
    }

    /// The same two lines as the Mac's (companion_live.receipt_lines): "18 tests passed · 3
    /// files changed" and "Took 9 min · $0.38".
    static func receiptLines(_ receipt: JarvisActivityAttributes.ContentState.Receipt) -> [String] {
        var first = [receipt.tests]
        if receipt.files == 1 { first.append("1 file changed") } else if receipt.files > 1 { first.append("\(receipt.files) files changed") }
        var second: [String] = []
        if receipt.seconds >= 60 {
            second.append("Took \(Int(Double(receipt.seconds) / 60 + 0.5)) min")
        } else if receipt.seconds > 0 {
            second.append("Took \(receipt.seconds) s")
        }
        if receipt.cost > 0 { second.append(String(format: "$%.2f", receipt.cost)) }
        return [first.filter { !$0.isEmpty }.joined(separator: " · "), second.joined(separator: " · ")]
    }

    /// "$1.42 so far", for the island's one line.
    var spentShort: String {
        spent.components(separatedBy: " · ").first(where: { $0.hasPrefix("$") }) ?? ""
    }

    /// What VoiceOver says for the whole card.
    var spoken: String {
        switch phase {
        case .asking:
            ([title, "needs your OK", question] + (command.isEmpty ? [] : ["Command: \(command)"])).joined(separator: ". ")
        case .working:
            ([title, step] + (spent.isEmpty ? [] : [spent])).joined(separator: ". ")
        case .done:
            ([doneTitle] + doneLines).joined(separator: ". ")
        }
    }
}
