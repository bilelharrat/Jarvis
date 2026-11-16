import Foundation
import Observation

/// What the iPhone's new-session bar starts (redesign 9 B, 2026-11-11): the project its chip
/// shows (kept after a start, so the next task can follow at once), the isolated copy, and
/// the model, effort and mode its label shows. The store keeps one, so it outlives the bar.
@MainActor
@Observable
final class NewTask {
    /// The project's name, as the Mac's /new takes it; "" until the Mac's projects come.
    var project = ""
    var isolated = false
    /// The model picked (its ref); nil: the Mac's default.
    var modelRef: String?
    /// The effort picked; nil: the Mac's default.
    var effort: String?
    /// The mode picked (Manual or Accept edits: what a phone may start in); nil: the Mac's
    /// default when it's one of those, else Manual.
    var mode: String?
    private(set) var starting = false
    /// Why the last start didn't happen (said above the bar); nil while all is well.
    var problem: String?
    /// The last start's session began but its pictures didn't reach it: the bar keeps them.
    private(set) var picturesFailed = false

    /// The chip's project when none is chosen yet (or the one chosen went): the one used last.
    func pickProject(_ byUse: [PhoneHome.RecentProject]) {
        if project.isEmpty || !byUse.contains(where: { $0.project.name == project }) {
            project = byUse.first?.project.name ?? ""
        }
    }

    func modelRef(_ options: PhoneOptions) -> String { modelRef ?? options.defaultModel }
    func effort(_ options: PhoneOptions) -> String { effort ?? options.defaultEffort }

    func mode(_ options: PhoneOptions) -> String {
        if let mode { return mode }
        return CodeModes.phone.contains { $0.id == options.defaultMode } ? options.defaultMode : "ask"
    }

    /// The label's words: the model's short name and, when the Mac says one, the effort
    /// ("Opus 5.5", "Medium").
    func label(_ options: PhoneOptions) -> (model: String, effort: String) {
        let ref = modelRef(options)
        let name = options.models.first { $0.ref == ref }?.name ?? (ref.isEmpty ? "Model" : ModelMenu.friendly(ref))
        let effort = effort(options)
        return (ModelMenu.short(name), effort.isEmpty ? "" : CodeEfforts.name(effort))
    }

    /// Starts it (POST /new, then its pictures): the new session's id once the Mac took it
    /// (0 when the Mac didn't say which), else nil with the problem said. The list is asked
    /// again and the new row lit; the project stays for the next one.
    /// `files`: the Mac paths of videos and documents uploaded first (BigFiles); they go with
    /// the first message (the companion's /api/code/new).
    func start(_ prompt: String, pictures: [CodeAttachment], files: [String] = [], store: EdenCodeStore) async -> Int? {
        guard let backend = store.backend, !starting else { return nil }
        let words = prompt.trimmed
        guard !project.isEmpty else {
            problem = "Choose a project first."
            return nil
        }
        guard !words.isEmpty || !pictures.isEmpty || !files.isEmpty else { return nil }
        starting = true
        problem = nil
        picturesFailed = false
        defer { starting = false }
        let options = store.options
        do {
            let ok = try await backend.newSession(directory: project, prompt: NewTask.prompt(words, pictures: !pictures.isEmpty, files: !files.isEmpty),
                                                  mode: mode(options), model: modelRef, isolated: isolated, effort: effort, files: files)
            guard ok.ok else {
                problem = ok.said.isEmpty ? "The session didn’t start." : ok.said
                return nil
            }
            if let id = ok.id, !pictures.isEmpty, let why = await Self.sendPictures(pictures, to: id, backend: backend) {
                picturesFailed = true
                problem = why
            }
            await store.refreshHome()
            if let id = ok.id { store.freshSession = id }
            return ok.id ?? 0
        } catch {
            problem = EdenCodeProblem.describe(error)
            return nil
        }
    }

    /// A new session's pictures, sent after it started: nil once they went, else what to tell
    /// the owner (the session started; its pictures are still in the bar).
    static func sendPictures(_ pictures: [CodeAttachment], to id: Int, backend: any CodeBackend) async -> String? {
        do {
            let ok = try await backend.send(id: id, text: "", pictures: pictures)
            if ok.ok { return nil }
            return picturesProblem(ok.said.isEmpty ? nil : ok.said)
        } catch {
            return picturesProblem(EdenCodeProblem.describe(error))
        }
    }

    nonisolated static func picturesProblem(_ why: String?) -> String {
        "The session started, but its pictures didn’t go" + (why.map { ": \($0)" } ?? ".") + " Open it and send them there."
    }

    /// What's left in the box once a start went: what was typed since (the words sent go).
    nonisolated static func draftAfterStart(now: String, sent: String) -> String {
        if now == sent { return "" }
        if now.hasPrefix(sent) { return String(now.dropFirst(sent.count)).trimmingCharacters(in: .whitespacesAndNewlines) }
        return now
    }

    /// The pictures left in the bar once a start went: the ones added since (and all of them
    /// when they didn't reach the session).
    nonisolated static func picturesAfterStart(now: [CodeAttachment], sent: [CodeAttachment], failed: Bool) -> [CodeAttachment] {
        failed ? now : now.filter { picture in !sent.contains { $0.id == picture.id } }
    }

    /// The first message's words: what was typed; with only pictures, "Look at these
    /// pictures."; with files, the Mac's line for each is enough.
    nonisolated static func prompt(_ words: String, pictures: Bool, files: Bool) -> String {
        guard words.isEmpty else { return words }
        return pictures && !files ? "Look at these pictures." : ""
    }
}
