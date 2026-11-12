import Foundation

/// The words on the input box's small label (the redesign's 5 A, 2026-11-11): "Opus 5.5 ·
/// Medium", the model and its effort, and the mode only when it's Plan or Bypass (the owner's
/// call: a risky mode is never hidden behind the sheet; Bypass is drawn in orange). The
/// new-task bar's label (9 B) reads the same way.
struct ModelLabelText: Equatable, Sendable {
    var model: String
    /// The effort's name ("Medium"); "" when the Mac doesn't say or Model Router picks it.
    var effort: String
    /// "Plan" or "Bypass"; "" for the others.
    var mode: String

    /// Bypass permissions: the mode is drawn in orange.
    var risky: Bool { mode == "Bypass" }

    /// "Opus 5.5 · Medium · Bypass": what VoiceOver says, with "effort" and "mode" said.
    var spoken: String {
        var parts = [model]
        if !effort.isEmpty { parts.append("\(effort) effort") }
        if !mode.isEmpty { parts.append(risky ? "Bypass permissions" : "\(mode) mode") }
        return parts.joined(separator: ", ")
    }

    /// "Opus 5.5 · Medium · Plan", as drawn.
    var words: String { [model, effort, mode].filter { !$0.isEmpty }.joined(separator: " · ") }

    /// The label's mode word: Plan and Bypass only.
    static func modeWord(_ mode: String) -> String {
        switch mode {
        case "plan": "Plan"
        case "auto": "Bypass"
        default: ""
        }
    }

    /// A session's: Model Router while it routes (it picks the effort for each message, so
    /// none is said), else the model's short name and the effort the Mac says it thinks at.
    static func session(_ view: PhoneView) -> ModelLabelText {
        let mode = modeWord(view.mode)
        if view.router { return ModelLabelText(model: "Model Router", effort: "", mode: mode) }
        let name = view.modelLabel.isEmpty ? (view.model.isEmpty ? "Model" : ModelMenu.friendly(view.model)) : view.modelLabel
        return ModelLabelText(model: ModelMenu.short(name), effort: view.effort.isEmpty ? "" : CodeEfforts.name(view.effort), mode: mode)
    }
}

/// The input box's one round button (5 A): Talk (read the last reply aloud) while the box is
/// empty, Send once something is typed; while the session works, Stop while it's empty and
/// Steer once words are typed (Queue instead sits above it then). A message with pictures
/// can't steer: it goes in after this step, so it's Send. With a card waiting, what's typed
/// answers the card: Send.
enum ComposerButton: Equatable, Sendable {
    case talk, send, steer, stop

    static func of(blank: Bool, pictures: Int, working: Bool, answering: Bool) -> ComposerButton {
        let empty = blank && pictures == 0
        if answering { return blank ? .talk : .send }
        if working {
            if empty { return .stop }
            return pictures > 0 ? .send : .steer
        }
        return empty ? .talk : .send
    }

    /// "Queue instead" above the box: only beside Steer.
    static func queues(blank: Bool, pictures: Int, working: Bool, answering: Bool) -> Bool {
        of(blank: blank, pictures: pictures, working: working, answering: answering) == .steer
    }
}

/// The model, effort and mode sheet's words and rows (05-composer-a-2).
enum SessionSettings {
    /// The sheet's first rows: Model Router, then the first three models with a key in the
    /// Mac's menu order (Claude's, then GPT's), and the session's own model when it isn't one
    /// of them. The rest are under More models, by provider.
    static func split(_ models: [PhoneOptions.Model], current ref: String) -> (top: [PhoneOptions.Model], more: [ModelMenu.Section]) {
        let sections = ModelMenu.sections(models)
        var top: [PhoneOptions.Model] = []
        var picked = 0
        for section in sections {
            for model in section.models {
                if model.router {
                    top.append(model)
                } else if picked < 3 && !model.needsKey {
                    top.append(model)
                    picked += 1
                }
            }
        }
        if let own = models.first(where: { $0.ref == ref && !ref.isEmpty }), !top.contains(where: { $0.ref == own.ref }) {
            top.append(own)
        }
        let shown = Set(top.map(\.ref))
        let more = sections.compactMap { section -> ModelMenu.Section? in
            let rest = section.models.filter { !shown.contains($0.ref) }
            return rest.isEmpty ? nil : ModelMenu.Section(title: section.title, models: rest)
        }
        return (top, more)
    }

    /// "Gemini, Kimi, Qwen3": More models' providers, by their family's name (a Mac's own
    /// models by theirs).
    static func moreSummary(_ sections: [ModelMenu.Section]) -> String {
        var names: [String] = []
        for section in sections {
            if ModelMenu.order.contains(section.title) {
                names.append(String(section.title.split(separator: " ").last ?? Substring(section.title)))
            } else if section.title == ModelMenu.local || section.title.isEmpty {
                names += section.models.map { String($0.name.split(separator: " ").first ?? Substring($0.name)) }
            } else {
                names.append(section.title)
            }
        }
        var seen = Set<String>()
        let unique = names.filter { seen.insert($0).inserted }
        return unique.count > 4 ? unique.prefix(3).joined(separator: ", ") + "…" : unique.joined(separator: ", ")
    }

    /// The line under the efforts: what the one picked does.
    static func effortNote(_ effort: String) -> String {
        switch effort {
        case "low": "Quick answers for small, clear steps. Higher costs more."
        case "medium": "A balance of speed and thought. Higher costs more."
        case "high": "Thinks harder on each step, and costs more."
        case "xhigh": "Thinks longer still, for hard problems. Costs more."
        case "max": "The most thought on every step. Costs the most."
        default: "Higher thinks harder, and costs more."
        }
    }

    /// A mode's line in the sheet.
    static func modeNote(_ mode: String) -> String {
        switch mode {
        case "ask": "Asks before each edit and command"
        case "edits": "Edits without asking. Commands still ask."
        case "plan": "Changes nothing until you approve the plan"
        case "auto": "Runs anything without asking"
        case "smart": "Set on your Mac"
        default: ""
        }
    }

    /// The sheet's modes: Manual, Accept edits, Plan and Bypass permissions (behind Face ID),
    /// as the Mac names them; a mode set on the Mac that isn't one of those (Auto) shows too,
    /// while the session is in it.
    static func modes(_ base: [PhoneOptions.Mode], current: String) -> [PhoneOptions.Mode] {
        var modes = CodeModes.forSession(base).filter { ["ask", "edits", "plan", "auto"].contains($0.id) }
        if !current.isEmpty, !modes.contains(where: { $0.id == current }) {
            modes.append(PhoneOptions.Mode(id: current, name: CodeModes.name(current)))
        }
        return modes
    }

    /// A mode the phone can switch to (Auto is the Mac's to turn on).
    static func pickable(_ mode: String) -> Bool { ["ask", "edits", "plan", "auto"].contains(mode) }
}
