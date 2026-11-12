import SwiftUI

/// The session's plan (the to-dos the Mac sends) under the transcript, in the chat and in the
/// iPad's rows: a glass card whose heading folds and opens it, "Plan · 5 of 18 done ›".
/// Folded, the step under way shows under the heading (the first not done); open, every step,
/// as before build 14 (a 56-step plan filled the screen). A plan of more than three steps opens
/// folded, a shorter one open, until the owner picks (PlanFolds). VoiceOver reads the heading
/// as one button: "Plan, 5 of 18 done, collapsed. Current step: Label the Notifications section".
struct PlanCard: View {
    let todos: [PhoneView.Todo]
    /// The session's name in PlanFolds.
    let name: String
    /// The screen's folds: the list keeps its top still while the plan opens or shuts, so the
    /// heading stays under the finger (as a turn's work line does).
    let folds: TurnFolds
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let memory = PlanFolds.shared
        let folded = memory.isFolded(name, count: todos.count)
        let current = Self.current(todos)
        VStack(alignment: .leading, spacing: 0) {
            Button {
                guard SwipeGuard.allowsTap() else { return }
                folds.hold(animation: reduceMotion ? nil : .snappy(duration: 0.25)) {
                    memory.choose(name, folded: !folded)
                }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    heading(folded: folded).frame(minHeight: 44)
                    if folded, let current { Self.step(current).padding(.bottom, 12) }
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Self.spoken(todos, folded: folded))
            .accessibilityHint(folded ? "Shows every step" : "Shows only the step under way")
            .accessibilityIdentifier("plan")
            if !folded {
                VStack(alignment: .leading, spacing: 6) {
                    // (By place: two steps can read the same.)
                    ForEach(Array(todos.enumerated()), id: \.offset) { _, todo in Self.step(todo) }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The glass behind the steps, not around them: wrapped in it, the heading's button took
        // the whole open card as its frame (a tap on its middle, or VoiceOver's finger on a
        // step, found the heading), as the background jobs' line did.
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.clear)
                .gGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    /// "Plan · 5 of 18 done" and the chevron (› folded, ⌄ open). At the largest text sizes the
    /// count goes under "Plan" rather than cut a word.
    private func heading(folded: Bool) -> some View {
        let title = Text("Plan").font(.eden(size: 13, weight: .semibold)).foregroundStyle(EdenTheme.muted)
        let count = Text(Self.progress(todos)).font(.eden(size: 13)).monospacedDigit().foregroundStyle(EdenTheme.muted)
        return HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    title
                    Text("·").font(.eden(size: 13)).foregroundStyle(EdenTheme.muted)
                    count
                }
                VStack(alignment: .leading, spacing: 2) { title; count }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.eden(size: 11, weight: .semibold))
                .foregroundStyle(EdenTheme.chevron)
                .rotationEffect(.degrees(folded ? 0 : 90))
        }
    }

    /// One step, ticked when done (its words wrap; none is cut).
    private static func step(_ todo: PhoneView.Todo) -> some View {
        Label(todo.text, systemImage: todo.done ? "checkmark.circle.fill" : "circle")
            .font(.eden(size: 14))
            .foregroundStyle(todo.done ? EdenTheme.muted : EdenTheme.ink)
    }

    /// "5 of 18 done".
    static func progress(_ todos: [PhoneView.Todo]) -> String {
        "\(todos.filter(\.done).count) of \(todos.count) done"
    }

    /// The step under way: the first not done (none once every one is).
    static func current(_ todos: [PhoneView.Todo]) -> PhoneView.Todo? {
        todos.first { !$0.done }
    }

    /// What VoiceOver reads for the heading: "Plan, 5 of 18 done, collapsed. Current step: …".
    static func spoken(_ todos: [PhoneView.Todo], folded: Bool) -> String {
        let heading = "Plan, \(progress(todos)), \(folded ? "collapsed" : "expanded")"
        guard let current = current(todos) else { return heading }
        return "\(heading). Current step: \(current.text)"
    }
}

/// Whether each session's plan is folded, as the owner last left it, for as long as the app
/// runs (nothing is written to disk). Until the owner picks, a session's plan follows its
/// length: folded past three steps, open up to three.
@MainActor
@Observable
final class PlanFolds {
    static let shared = PlanFolds()
    /// Up to this many steps, a plan starts open.
    static let few = 3

    private var chosen: [String: Bool] = [:]

    /// A session's name here: its Mac's key (MacStore.key) and its id. Two Macs, or the demo,
    /// can have a session 5 each.
    static func name(mac: String, session: Int) -> String { "\(mac)#\(session)" }

    /// A plan of this many steps starts folded.
    static func foldedByDefault(_ count: Int) -> Bool { count > few }

    func isFolded(_ name: String, count: Int) -> Bool {
        chosen[name] ?? Self.foldedByDefault(count)
    }

    /// The owner folded or opened the session's plan: it stays so, however long it grows.
    func choose(_ name: String, folded: Bool) {
        chosen[name] = folded
    }
}
