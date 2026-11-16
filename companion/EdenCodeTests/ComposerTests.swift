import UIKit
import XCTest
@testable import EdenCode

/// The iPhone's input box and approval card (the redesign's 5 A and 4 A, 2026-11-11), in their
/// rules: the label's words, the one round button's four states and Queue instead, the sheet's
/// rows, the effort the Mac's view carries and the phone sets, and the small card's line,
/// command, answers and what words typed under it answer.
final class ComposerTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try LiveBackend.decode(T.self, Data(json.utf8))
    }

    // MARK: - The label

    func testTheLabelSaysTheModelAndEffortAndOnlyARiskyMode() {
        var view = PhoneView(id: 5)
        view.model = "claude:opus"
        view.modelLabel = "Claude Opus 5.5"
        view.effort = "medium"
        view.mode = "ask"
        XCTAssertEqual(ModelLabelText.session(view).words, "Opus 5.5 · Medium")
        view.mode = "edits"
        XCTAssertEqual(ModelLabelText.session(view).words, "Opus 5.5 · Medium")
        view.mode = "plan"
        XCTAssertEqual(ModelLabelText.session(view).words, "Opus 5.5 · Medium · Plan")
        XCTAssertFalse(ModelLabelText.session(view).risky)
        view.mode = "auto"
        XCTAssertEqual(ModelLabelText.session(view).words, "Opus 5.5 · Medium · Bypass")
        XCTAssertTrue(ModelLabelText.session(view).risky)
        XCTAssertEqual(ModelLabelText.session(view).spoken, "Opus 5.5, Medium effort, Bypass permissions")
        view.mode = "smart"  // (Auto, set on the Mac: not on the label)
        view.effort = "xhigh"
        XCTAssertEqual(ModelLabelText.session(view).words, "Opus 5.5 · Extra high")
    }

    func testModelRouterPicksTheEffortSoTheLabelDoesntSayOne() {
        var view = PhoneView(id: 11)
        view.model = "router"
        view.modelLabel = "Model Router"
        view.router = true
        view.effort = "high"
        XCTAssertEqual(ModelLabelText.session(view).words, "Model Router")
        view.mode = "plan"
        XCTAssertEqual(ModelLabelText.session(view).words, "Model Router · Plan")
    }

    func testAnOlderMacsViewHasNoEffortAndTheLabelLeavesItOut() throws {
        let view = try decode(PhoneView.self, #"{"id": 5, "model": "claude:sonnet", "model_label": "Claude Sonnet 5.5"}"#)
        XCTAssertEqual(view.effort, "")
        XCTAssertEqual(ModelLabelText.session(view).words, "Sonnet 5.5")
        let newer = try decode(PhoneView.self, #"{"id": 5, "model": "claude:sonnet", "model_label": "Claude Sonnet 5.5", "effort": "low"}"#)
        XCTAssertEqual(newer.effort, "low")
        XCTAssertEqual(ModelLabelText.session(newer).words, "Sonnet 5.5 · Low")
    }

    // MARK: - The round button and Queue instead

    func testTheOneRoundButton() {
        // At rest: Talk while empty, Send once typed (or a picture added).
        XCTAssertEqual(ComposerButton.of(blank: true, pictures: 0, working: false, answering: false), .talk)
        XCTAssertEqual(ComposerButton.of(blank: false, pictures: 0, working: false, answering: false), .send)
        XCTAssertEqual(ComposerButton.of(blank: true, pictures: 2, working: false, answering: false), .send)
        // While it works: Stop while empty, Steer once words are typed; pictures can't steer.
        XCTAssertEqual(ComposerButton.of(blank: true, pictures: 0, working: true, answering: false), .stop)
        XCTAssertEqual(ComposerButton.of(blank: false, pictures: 0, working: true, answering: false), .steer)
        XCTAssertEqual(ComposerButton.of(blank: false, pictures: 1, working: true, answering: false), .send)
        // A card waits: the words answer it.
        XCTAssertEqual(ComposerButton.of(blank: true, pictures: 0, working: false, answering: true), .talk)
        XCTAssertEqual(ComposerButton.of(blank: false, pictures: 0, working: false, answering: true), .send)
        XCTAssertEqual(ComposerButton.of(blank: false, pictures: 0, working: true, answering: true), .send)
    }

    func testQueueInsteadOnlyBesideSteer() {
        XCTAssertTrue(ComposerButton.queues(blank: false, pictures: 0, working: true, answering: false))
        XCTAssertFalse(ComposerButton.queues(blank: true, pictures: 0, working: true, answering: false))
        XCTAssertFalse(ComposerButton.queues(blank: false, pictures: 0, working: false, answering: false))
        XCTAssertFalse(ComposerButton.queues(blank: false, pictures: 1, working: true, answering: false))
        XCTAssertFalse(ComposerButton.queues(blank: false, pictures: 0, working: true, answering: true))
    }

    // MARK: - The sheet

    func testTheSheetShowsTheFirstModelsAndTheRestUnderMore() {
        let models = DemoBackend.shared.optionsNow.models
        let split = SessionSettings.split(models, current: "claude:opus")
        XCTAssertEqual(split.top.map(\.name), ["Model Router", "Claude Opus 5.5", "Claude Sonnet 5.5", "GPT-6.1 Sol"])
        XCTAssertEqual(SessionSettings.moreSummary(split.more), "Gemini, Kimi, Qwen3")
        // Every model is somewhere, once.
        XCTAssertEqual(Set(split.top.map(\.ref) + split.more.flatMap { $0.models.map(\.ref) }), Set(models.map(\.ref)))
        // The session's own model stays in sight (checked), though it's one of the rest.
        let kimi = SessionSettings.split(models, current: "custom:k27")
        XCTAssertEqual(kimi.top.last?.ref, "custom:k27")
        XCTAssertFalse(kimi.more.flatMap(\.models).contains { $0.ref == "custom:k27" })
    }

    func testTheSheetsModesAndWords() {
        let modes = SessionSettings.modes(CodeModes.phone, current: "ask")
        XCTAssertEqual(modes.map(\.id), ["ask", "edits", "plan", "auto"])
        XCTAssertEqual(modes.map(\.name), ["Manual", "Accept edits", "Plan", "Bypass permissions"])
        // Auto, set on the Mac, shows while the session is in it, and can't be picked here.
        XCTAssertEqual(SessionSettings.modes(CodeModes.phone, current: "smart").map(\.id), ["ask", "edits", "plan", "auto", "smart"])
        XCTAssertFalse(SessionSettings.pickable("smart"))
        XCTAssertTrue(SessionSettings.pickable("auto"))
        XCTAssertEqual(SessionSettings.modeNote("plan"), "Changes nothing until you approve the plan")
        XCTAssertEqual(SessionSettings.modeNote("auto"), "Runs anything without asking")
        XCTAssertEqual(SessionSettings.effortNote("medium"), "A balance of speed and thought. Higher costs more.")
        for effort in CodeEfforts.all { XCTAssertFalse(SessionSettings.effortNote(effort).isEmpty) }
    }

    @MainActor
    func testAnEffortPickedGoesToTheMacAndComesBackInTheView() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        defer { store.endDemo() }
        let backend = DemoBackend.shared
        let model = SessionModel(id: 5, backend: backend)
        model.apply(try await backend.session(id: 5, after: 0, seen: 0, v: "", wait: 0))
        XCTAssertEqual(model.view.effort, "medium")
        await model.setEffort("high")
        XCTAssertEqual(model.view.effort, "high")
        // The Mac's next answer says it too (the demo keeps the pick, as a Mac would).
        let next = try await backend.session(id: 5, after: 0, seen: 0, v: "", wait: 0)
        XCTAssertEqual(next.effort, "high")
        XCTAssertEqual(ModelLabelText.session(next).words, "Opus 5.5 · High")
        // Plan, as the window switches it; the label says so.
        await model.setMode("plan")
        XCTAssertEqual(model.view.mode, "plan")
        XCTAssertEqual(ModelLabelText.session(model.view).words, "Opus 5.5 · High · Plan")
        // A model from the sheet.
        let sonnet = try XCTUnwrap(backend.optionsNow.models.first { $0.ref == "claude:sonnet" })
        await model.setModel(sonnet)
        let after = try await backend.session(id: 5, after: 0, seen: 0, v: "", wait: 0)
        XCTAssertEqual(after.model, "claude:sonnet")
        XCTAssertEqual(ModelLabelText.session(after).words, "Sonnet 5.5 · High · Plan")
    }

    // MARK: - The small card

    /// A Bash card as a Mac sends it (tasks.py's choices, code_phone.card's fields).
    private let bashCard = #"""
    {"id": "c1", "question": "Eden Code in askeden wants to run a command",
     "detail": "$ wrangler d1 migrations apply eden --remote",
     "choices": [{"id": "allow", "label": "Yes"},
                 {"id": "always", "label": "Yes, and don't ask again for wrangler d1 commands in askeden"},
                 {"id": "deny", "label": "No, and tell Claude what to do differently"}],
     "source": "code", "task_id": 6, "mac_only": false, "tool": "Bash", "face_id": true,
     "summary": "Run a database migration"}
    """#

    func testABashCardIsTheSmallCard() throws {
        let card = try decode(PhoneCard.self, bashCard)
        XCTAssertTrue(card.compact)
        XCTAssertEqual(card.summary, "Run a database migration")
        XCTAssertEqual(card.line, "Run a database migration")
        XCTAssertEqual(card.command, "wrangler d1 migrations apply eden --remote")
        XCTAssertEqual(card.allowChoice?.id, "allow")
        XCTAssertEqual(card.noChoice.id, "deny")
        XCTAssertTrue(card.needsFaceID(try XCTUnwrap(card.allowChoice)))
        XCTAssertFalse(card.needsFaceID(card.noChoice))
        // "Always for this command": the Mac's own standing yes, Face ID saying its scope.
        let always = try XCTUnwrap(card.linkChoice)
        XCTAssertEqual(always.id, "always")
        XCTAssertEqual(card.linkWords(always), "Always for this command")
        XCTAssertTrue(card.needsFaceID(always))
        XCTAssertEqual(card.standingReason(always), "Don't ask again for wrangler d1 commands in askeden")
        // Words typed under it go back as its no, as the box says.
        XCTAssertEqual(card.wordsChoice.id, "deny")
        XCTAssertEqual(card.boxPrompt, "Or say what to do instead…")
        XCTAssertEqual(CompactAskCard.symbol(card), "apple.terminal")
    }

    func testWithoutTheStepsWordsTheLineIsTheQuestionShortened() throws {
        var json = bashCard.replacingOccurrences(of: "Run a database migration", with: "")
        var card = try decode(PhoneCard.self, json)
        XCTAssertEqual(card.summary, "")
        XCTAssertEqual(card.line, "Run a command")
        json = json.replacingOccurrences(of: "Eden Code in askeden wants to run a command", with: "Land this copy into its branch?")
        card = try decode(PhoneCard.self, json)
        XCTAssertEqual(card.line, "Land this copy into its branch?")
    }

    func testAnEditCardOffersAllEditsAsItsLink() {
        let card = PhoneCard(approval: Approval(id: "e", question: "Eden Code in shop wants to edit a file", detail: "src/app.ts",
                                                choices: [ApprovalChoice(id: "allow", label: "Yes"),
                                                          ApprovalChoice(id: "allow_edits", label: "Yes, allow all edits this session"),
                                                          ApprovalChoice(id: "deny", label: "No, and tell Claude what to do differently")],
                                                source: .code, taskID: 3), tool: "Edit")
        XCTAssertTrue(card.compact)
        XCTAssertEqual(card.line, "Edit a file")
        XCTAssertEqual(card.allowChoice?.id, "allow")
        XCTAssertEqual(card.linkChoice?.id, "allow_edits")
        XCTAssertEqual(card.linkWords(card.linkChoice!), "Allow all edits this session")
        XCTAssertFalse(card.needsFaceID(card.allowChoice!))  // (an edit: no Face ID)
        XCTAssertEqual(CompactAskCard.symbol(card), "pencil")
    }

    /// The full card (the iPad's) cuts its command after six lines (R3-71): a longer one, in
    /// lines or in wrapping, offers the whole command before Allow; a short one doesn't.
    func testTheFullCardOffersALongCommandWhole() {
        let heredoc = "cat > migrate.sql <<'EOF'\n" + (1...20).map { "UPDATE t SET c = \($0);" }.joined(separator: "\n") + "\nEOF"
        XCTAssertTrue(AskCard.commandIsCut(heredoc))
        XCTAssertTrue(AskCard.commandIsCut("$ " + String(repeating: "curl -H 'x: y' https://example.com/a ", count: 12)))
        XCTAssertFalse(AskCard.commandIsCut("$ npm test"))
        XCTAssertFalse(AskCard.commandIsCut((1...6).map { "line \($0)" }.joined(separator: "\n")))
        XCTAssertTrue(AskCard.commandIsCut((1...7).map { "line \($0)" }.joined(separator: "\n")))
    }

    /// A command copied from its card stays on this iPhone and expires (R3-79).
    func testACopiedCommandStaysOnThisPhoneAndExpires() throws {
        let now = Date()
        let options = PrivateClipboard.options(now: now)
        XCTAssertEqual(options[.localOnly] as? Bool, true, "it goes to the owner's other devices")
        let expires = try XCTUnwrap(options[.expirationDate] as? Date)
        XCTAssertEqual(expires.timeIntervalSince(now), PrivateClipboard.lasts, accuracy: 0.001)
        let board = try XCTUnwrap(UIPasteboard(name: UIPasteboard.Name("eden-sweep-test"), create: true))
        defer { UIPasteboard.remove(withName: board.name) }
        PrivateClipboard.copy("curl -H 'Authorization: Bearer x'", to: board)
        XCTAssertEqual(board.string, "curl -H 'Authorization: Bearer x'")
    }

    func testAQuestionAPlanAndAMacOnlyCardKeepTheFullCard() throws {
        // A Claude question as a Mac sends it: its options, Skip last, free words allowed.
        let question = try decode(PhoneCard.self, #"""
        {"id": "q", "question": "Which sign-in?", "choices": [{"id": "opt0", "label": "Passkey first"},
         {"id": "opt1", "label": "Email link first"}, {"id": "skip", "label": "Skip"}], "task_id": 6,
         "ask_kind": "question", "free_choices": ["pick", "other"], "tool": "AskUserQuestion"}
        """#)
        XCTAssertFalse(question.compact)
        XCTAssertEqual(question.noChoice.id, "skip")
        XCTAssertEqual(question.yesChoices.map(\.id), ["opt0", "opt1"])  // (Skip isn't an option too)
        XCTAssertEqual(question.wordsChoice.id, "other")  // own words answer it
        XCTAssertEqual(question.boxPrompt, "Or answer in your own words…")
        XCTAssertEqual(AskCard.noLabel(question), "Skip")
        // A plan to approve: its two Go's are the options, Keep planning (with words) the no.
        let plan = try decode(PhoneCard.self, #"""
        {"id": "p", "question": "Approve the plan?", "choices": [{"id": "plan_edits", "label": "Go, auto-accept edits"},
         {"id": "plan_ask", "label": "Go, ask before edits"}, {"id": "plan_keep", "label": "Keep planning"}],
         "task_id": 6, "ask_kind": "plan", "tool": "ExitPlanMode"}
        """#)
        XCTAssertTrue(plan.isPlan)
        XCTAssertFalse(plan.compact)
        XCTAssertEqual(plan.yesChoices.map(\.id), ["plan_edits", "plan_ask"])
        XCTAssertEqual(plan.wordsChoice.id, "plan_keep")
        XCTAssertEqual(plan.boxPrompt, "Or say what to change…")
        XCTAssertEqual(AskCard.noLabel(plan), "Keep planning")
        // One only the Mac may allow: its no is all the phone gives.
        let macOnly = PhoneCard(approval: Approval(id: "m", question: "Eden Code in shop wants to run a command", detail: "$ rm -rf build",
                                                   source: .code, taskID: 6), macOnly: true, tool: "Bash")
        XCTAssertFalse(macOnly.compact)
        XCTAssertEqual(macOnly.wordsChoice.id, macOnly.noChoice.id)
        XCTAssertEqual(macOnly.boxPrompt, "Or say what to do instead…")
    }

    @MainActor
    func testWordsTypedUnderTheCardAnswerIt() async throws {
        let store = EdenCodeStore()
        store.startDemo()
        defer { store.endDemo() }
        let card = DemoBackend.migrationCard
        XCTAssertTrue(card.compact)
        XCTAssertEqual(card.line, "Run a database migration")
        XCTAssertTrue(store.home.attention.contains { $0.id == card.id })
        // (What SessionScreen.submit sends: the card's words choice, with the words.)
        let ok = await store.answer(card, card.wordsChoice, feedback: "Use a new migration file instead")
        XCTAssertTrue(ok)
        XCTAssertFalse(store.home.attention.contains { $0.id == card.id }, "the card is still up")
    }
}
