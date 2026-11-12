import Observation
import SwiftUI

/// The iPhone's session read as a chat (redesign item 3 A, 03-session-a, a-2 and a-3): the
/// owner's words, one line for the turn's work ("Worked 9 min · 12 steps ›", which opens into
/// compact step rows; live while the turn runs: "◌ Working 1 min · Restarting Eden Code ›"),
/// Eden's reply, a chip for the files ("4 files +42 −7 ›", the Changes screen) and the receipt as
/// a quiet line ("✓ 43 tests passed · $1.19"). A compact width only: the iPad's regular width
/// keeps TranscriptRows.
///
/// Like TranscriptRows, the rows are lazy and their own views, each holding its row's box
/// (Kept), so the screen drawn again for anything else (a key, a status, the home poll) leaves
/// them alone, and a new entry draws only its own row. What they share by reference (the open
/// work lines, the session for the live line) compares by identity.
struct ChatRows: View, Equatable {
    let rows: [Kept<ChatRow>]
    let inner: CGFloat
    let session: Int
    let folds: TurnFolds
    let model: SessionModel

    static func == (a: Self, b: Self) -> Bool {
        Kept.same(a.rows, b.rows) && a.inner == b.inner && a.session == b.session && a.folds === b.folds && a.model === b.model
    }

    var body: some View {
        let _ = BodyCount.tick("ChatRows")
        ForEach(rows) { row in
            ChatRowView(row: row, inner: inner, session: session, folds: folds, model: model)
                .padding(.top, row.value.top)
                .id(row.id)
        }
    }
}

/// Which turns' work lines are open, and the screen holding its place while one opens (the
/// steps open below the line: the line stays where the finger was).
@MainActor
@Observable
final class TurnFolds {
    private(set) var open: Set<String> = []
    /// A line is opening or shutting: the list keeps its top still (not its end).
    private(set) var holding = false
    @ObservationIgnored private var holds = 0

    func isOpen(_ id: String) -> Bool { open.contains(id) }

    func toggle(_ id: String) {
        hold {
            if open.contains(id) { open.remove(id) } else { open.insert(id) }
        }
    }

    /// Something in the list opens or shuts below where the finger is (a turn's steps, the
    /// plan: PlanCard): the list keeps its top still meanwhile, so what was tapped stays put.
    func hold(animation: Animation? = .snappy(duration: 0.25), _ change: () -> Void) {
        holds += 1
        let mine = holds
        holding = true
        withAnimation(animation, change)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, self.holds == mine else { return }
            self.holding = false
        }
    }
}

/// One row of the chat. It holds its row's box (Kept) and plain values, all a word wide: the
/// same row is the same in memory, and isn't drawn again (what it reads from the folds and the
/// session, only a work line does, and it hears those itself).
struct ChatRowView: View, Equatable {
    let row: Kept<ChatRow>
    let inner: CGFloat
    let session: Int
    let folds: TurnFolds
    let model: SessionModel

    static func == (a: Self, b: Self) -> Bool {
        a.row === b.row && a.inner == b.inner && a.session == b.session && a.folds === b.folds && a.model === b.model
    }

    var body: some View {
        let _ = BodyCount.tick("ChatRow")
        let row = self.row.value
        switch row.kind {
        case .user(let entry):
            TranscriptRow(row: .user(entry), inner: inner, filesChanged: 0, session: session)
        case .reply(let entry):
            TranscriptRow(row: .reply(entry), inner: inner, filesChanged: 0, session: session)
        case .note(let entry):
            TranscriptRow(row: .note(entry), inner: inner, filesChanged: 0, session: session)
        case .artifact(let entry):
            TranscriptRow(row: .artifact(entry), inner: inner, filesChanged: 0, session: session)
        case .work(let work):
            WorkRow(id: row.id, work: work, inner: inner, folds: folds, model: model)
        case .receipt(let turn):
            TurnReceiptView(turn: turn, session: session)
        }
    }
}

// MARK: - The work line

/// A turn's work: its line, and its steps under it once it's open. It keeps the space below it
/// (10 under the line, 12 under the open steps: session.css). The line is 20 pt, as in the
/// mockup; its button is 44 pt tall, into the space around it (.work::before), so nothing moves.
struct WorkRow: View {
    let id: String
    let work: TurnWork
    let inner: CGFloat
    let folds: TurnFolds
    let model: SessionModel
    @ScaledMetric(relativeTo: .subheadline) private var line: CGFloat = 20

    var body: some View {
        let open = folds.isOpen(id)
        let extra = max(0, (44 - line) / 2)
        // (Only the live line reads what the session is doing now.)
        let doing = work.live ? model.view.doing.replacingOccurrences(of: "…", with: "").trimmed : ""
        VStack(alignment: .leading, spacing: 8) {
            Button { if SwipeGuard.allowsTap() { folds.toggle(id) } } label: {
                Group {
                    if work.live {
                        LiveWorkLine(work: work, doing: doing, open: open)
                    } else {
                        WorkLine(work: work, open: open)
                    }
                }
                .frame(minHeight: line)
                .padding(.vertical, extra)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Hides the steps" : "Shows the steps")
            .accessibilityAddTraits(work.live ? .updatesFrequently : [])
            .padding(.vertical, -extra)
            if open {
                WorkList(work: work, doing: doing)
                    .frame(maxWidth: inner * 0.88 + 28, alignment: .leading)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.bottom, open ? 12 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Worked 9 min · 12 steps ›" (with "· 1 failed" in red when a failure was never put right).
struct WorkLine: View {
    let work: TurnWork
    let open: Bool

    var body: some View {
        let time = work.seconds.map(TurnTime.done)
        let lead = time.map { "Worked \($0)" } ?? "Worked"
        let steps = "\(work.steps) step\(work.steps == 1 ? "" : "s")"
        WorkWords(lead: lead, rest: steps, restInk: EdenTheme.muted,
                  failed: work.failed > 0 ? "\(work.failed) failed" : nil, open: open, spinner: false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([work.seconds.map { "Worked \(TurnTime.doneSpoken($0))" } ?? "Worked", steps,
                                 work.failed > 0 ? "\(work.failed) failed" : nil].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The turn running now: "◌ Working 1 min · Restarting Eden Code ›". Its row alone reads what
/// the session is doing; its time counts on its own (WorkClock), redrawing only these words.
struct LiveWorkLine: View {
    let work: TurnWork
    let doing: String
    let open: Bool
    /// When this phone first saw the turn working: its time when the turn's own is unknown.
    @State private var seen = Date()

    var body: some View {
        let start = Self.start(work.start, seen: seen)
        TimelineView(WorkClock(start: start)) { context in
            let gone = max(0, Int(context.date.timeIntervalSince(start)))
            WorkWords(lead: "Working \(TurnTime.text(gone))", rest: doing.isEmpty ? nil : doing, restInk: EdenTheme.ink2,
                      failed: nil, open: open, spinner: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Working \(TurnTime.spoken(gone))" + (doing.isEmpty ? "" : ": \(doing)"))
        }
    }

    /// The turn's own start, unless it's in the future or over a day ago (a Mac whose clock
    /// or time zone isn't this phone's): then when this phone first saw it.
    static func start(_ start: Date?, seen: Date) -> Date {
        guard let start, start <= Date().addingTimeInterval(5), Date().timeIntervalSince(start) < 86_400 else { return seen }
        return min(start, Date())
    }
}

/// The live line's clock: every second for its first minute, then on each whole minute (its
/// words say minutes then), so the row redraws as little as its words change.
struct WorkClock: TimelineSchedule {
    let start: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next = startDate
        let begin = start
        return AnyIterator {
            let now = next
            let gone = now.timeIntervalSince(begin)
            if gone < 59 {
                next = begin.addingTimeInterval((gone.rounded(.down) + 1))
            } else {
                next = begin.addingTimeInterval(((gone / 60).rounded(.down) + 1) * 60)
            }
            if next <= now { next = now.addingTimeInterval(1) }
            return now
        }
    }
}

/// The line's words: lead in the darker ink ("Worked 9 min"), "·", the rest ("12 steps", or
/// what it's doing), "· 1 failed" in red, a chevron (down once open). One line, as the mockup;
/// at the largest text sizes it wraps rather than cut a word.
private struct WorkWords: View {
    let lead: String
    let rest: String?
    let restInk: Color
    let failed: String?
    let open: Bool
    let spinner: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                if spinner { Spinner(size: 14).padding(.trailing, 3) }
                Text(lead).font(.eden(size: 14, weight: .medium)).foregroundStyle(EdenTheme.ink2)
                if let rest {
                    Text("·").font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                    Text(rest).font(.eden(size: 14)).foregroundStyle(restInk)
                }
                if let failed {
                    Text("·").font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                    Text(failed).font(.eden(size: 14)).foregroundStyle(EdenTheme.failInk)
                }
                chevron.padding(.leading, 3)
            }
            .lineLimit(1)
            .fixedSize()
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if spinner { Spinner(size: 14) }
                wrapped
            }
        }
        .padding(.leading, 1)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.eden(size: 11, weight: .semibold))
            .foregroundStyle(EdenTheme.chevron)
            .rotationEffect(.degrees(open ? 90 : 0))
    }

    /// The same words as one text that wraps (Dynamic Type's largest sizes).
    private var wrapped: Text {
        let dot = Text(" · ").foregroundStyle(EdenTheme.muted)
        var text = Text(lead).fontWeight(.medium).foregroundStyle(EdenTheme.ink2)
        if let rest { text = Text("\(text)\(dot)\(Text(rest).foregroundStyle(restInk))") }
        if let failed { text = Text("\(text)\(dot)\(Text(failed).foregroundStyle(EdenTheme.failInk))") }
        let mark = Text(Image(systemName: open ? "chevron.down" : "chevron.right")).foregroundStyle(EdenTheme.chevron)
        return Text("\(text)  \(mark)").font(.eden(size: 14))
    }
}

/// The turn's steps, opened: compact rows (an icon, the words, a check) in one glass panel,
/// with the replies between them as they came (03-session-a-2).
struct WorkList: View {
    let work: TurnWork
    /// What the session is doing now (the live turn's): its step is the one under way (a
    /// spinner, not a check). "" for a turn that's done.
    let doing: String
    @ScaledMetric(relativeTo: .subheadline) private var icon: CGFloat = 15
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 28
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let running = Self.running(work, doing: doing)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(work.items) { item in
                if item.role == .tool {
                    step(item, running: item.i == running)
                } else {
                    said(item)
                }
            }
            if work.items.isEmpty {
                Text("No steps yet").font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                    .frame(minHeight: rowHeight)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gGlass(RoundedRectangle(cornerRadius: 16, style: .continuous), pathShadow: true)
    }

    /// The step under way (a spinner, not a check): the live turn's last step, while the session
    /// says it's doing it (or its line still ends in "…"), unless it failed. Its line only: a
    /// finished step's output can end in "…" too (companion_api._entry cuts it short so).
    static func running(_ work: TurnWork, doing: String) -> Int? {
        guard work.live, let last = work.items.last(where: { $0.role == .tool }), !last.failedStep else { return nil }
        let line = last.stepLine
        let saysSo = line.hasSuffix("…") || line.lowercased().contains("running…")
        return saysSo || (!doing.isEmpty && last.stepWords(running: true) == doing) ? last.i : nil
    }

    private func step(_ item: PhoneEntry, running: Bool) -> some View {
        let failed = !running && item.failedStep
        let words = item.stepWords(running: running)
        return HStack(spacing: 10) {
            Image(systemName: item.stepIcon)
                .font(.eden(size: 13))
                .foregroundStyle(EdenTheme.muted)
                .frame(width: icon, height: icon)
            Text(words)
                .font(.eden(size: 14))
                .foregroundStyle(EdenTheme.ink2)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if running {
                    Spinner(size: 13)
                } else {
                    Text(failed ? "✗" : "✓")
                        .font(.eden(size: 13, weight: .semibold))
                        .foregroundStyle(failed ? EdenTheme.failInk : EdenTheme.checkGreen)
                }
            }
            .frame(width: 14)
        }
        .frame(minHeight: rowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((running ? "Running: " : failed ? "Failed: " : "Done: ") + words)
        .accessibilityAddTraits(.isStaticText)
    }

    /// A reply between the steps, as it was said.
    private func said(_ item: PhoneEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "text.bubble")
                .font(.eden(size: 13))
                .foregroundStyle(EdenTheme.muted)
                .frame(width: icon)
            Text(ReplyMarkdown.text(item.text))
                .font(.eden(size: 14))
                .foregroundStyle(EdenTheme.muted)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Eden: \(item.text)")
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - The files chip and the receipt's line

/// Under a turn's reply: a chip for its files ("4 files +42 −7 ›", the Changes screen), then
/// its receipt as one quiet line ("✓ 43 tests passed · $1.19").
struct TurnReceiptView: View {
    let turn: TurnReceipt
    let session: Int

    var body: some View {
        let files = turn.receipt.fileCount
        VStack(alignment: .leading, spacing: 9) {
            if files > 0 { FilesChip(receipt: turn.receipt, session: session) }
            ReceiptLine(turn: turn)
                .padding(.top, files > 0 ? 0 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "[±] 4 files +42 −7 ›": the turn's files, opening the Changes screen. The chip is the
/// mockup's 37 pt; its target is 44 pt, into the space around it.
struct FilesChip: View {
    let receipt: PhoneReceipt
    let session: Int
    @Environment(EdenCodeStore.self) private var store
    @ScaledMetric(relativeTo: .subheadline) private var chip: CGFloat = 36.7

    var body: some View {
        let extra = max(0, (44 - chip) / 2)
        let files = receipt.fileCount
        Button { if SwipeGuard.allowsTap() { store.showChanges(session) } } label: {
            // One line, as the mockup; at the largest text sizes, words that wrap instead of
            // being cut ("123 files +4200 −310").
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 7) {
                    DiffGlyph().stroke(EdenTheme.ink, lineWidth: 1.6).frame(width: 16, height: 16)
                    Text("\(files) file\(files == 1 ? "" : "s")").foregroundStyle(EdenTheme.ink)
                    if let added = receipt.added, let removed = receipt.removed {
                        HStack(spacing: 5) {
                            Text("+\(added)").foregroundStyle(EdenTheme.checkGreen)
                            Text("−\(removed)").foregroundStyle(EdenTheme.failInk)
                        }
                        .monospacedDigit()
                    }
                    Image(systemName: "chevron.right")
                        .font(.eden(size: 11, weight: .semibold))
                        .foregroundStyle(EdenTheme.chevron)
                        .padding(.leading, 4)
                }
                .lineLimit(1)
                .fixedSize()
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    DiffGlyph().stroke(EdenTheme.ink, lineWidth: 1.6).frame(width: 16, height: 16)
                    wrapped(files)
                }
            }
            .font(.eden(size: 14))
            .padding(.leading, 14)
            .padding(.trailing, 13)
            .padding(.vertical, 10)
            .gGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
            .padding(.vertical, extra)
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.97))
        .padding(.vertical, -extra)
        .accessibilityLabel(Self.spoken(receipt))
        .accessibilityHint("Opens the changes")
    }

    /// The chip's words as one text that wraps.
    private func wrapped(_ files: Int) -> Text {
        var text = Text("\(files) file\(files == 1 ? "" : "s")").foregroundStyle(EdenTheme.ink)
        if let added = receipt.added, let removed = receipt.removed {
            text = Text("\(text) \(Text("+\(added)").foregroundStyle(EdenTheme.checkGreen)) \(Text("−\(removed)").foregroundStyle(EdenTheme.failInk))")
        }
        let mark = Text(Image(systemName: "chevron.right")).foregroundStyle(EdenTheme.chevron)
        return Text("\(text)  \(mark)")
    }

    static func spoken(_ receipt: PhoneReceipt) -> String {
        let files = receipt.fileCount
        var words = "\(files) file\(files == 1 ? "" : "s") changed"
        if let added = receipt.added, let removed = receipt.removed {
            words += ", \(added) line\(added == 1 ? "" : "s") added, \(removed) removed"
        }
        return words + ". See the changes"
    }
}

/// "✓ 43 tests passed · $1.19": the receipt's tests, what the turn cost, its time when no
/// work line says it, and "High risk" when the receipt says so (so it never hides here).
struct ReceiptLine: View {
    let turn: TurnReceipt

    var body: some View {
        let parts = Self.parts(turn)
        // One line, as the mockup; at the largest text sizes, one text that wraps instead.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) {
                Text(parts.mark).fontWeight(.semibold).foregroundStyle(parts.markInk)
                ForEach(Array(parts.words.enumerated()), id: \.offset) { index, word in
                    if index > 0 { Text("·").foregroundStyle(EdenTheme.muted) }
                    Text(word.text).foregroundStyle(word.ink)
                }
            }
            .lineLimit(1)
            .fixedSize()
            wrapped(parts)
        }
        .font(.eden(size: 13))
        .padding(.leading, 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(parts.spoken)
        // (Words to read, not a control: Apple's audit holds an element without a trait to a
        // control's 44 pt.)
        .accessibilityAddTraits(.isStaticText)
    }

    private func wrapped(_ parts: Parts) -> Text {
        var text = Text(parts.mark).fontWeight(.semibold).foregroundStyle(parts.markInk)
        for (index, word) in parts.words.enumerated() {
            let dot = Text(index == 0 ? " " : " · ").foregroundStyle(EdenTheme.muted)
            text = Text("\(text)\(dot)\(Text(word.text).foregroundStyle(word.ink))")
        }
        return text
    }

    struct Word: Equatable {
        var text: String
        var ink: Color
    }

    struct Parts {
        var mark: String
        var markInk: Color
        var words: [Word]
        var spoken: String
    }

    static func parts(_ turn: TurnReceipt) -> Parts {
        let receipt = turn.receipt
        let tests = receipt.testsRow ?? PhoneReceipt.Row(mark: .warn, text: "No tests run")
        let (mark, ink): (String, Color) = switch tests.mark {
        case .good: ("✓", EdenTheme.checkGreen)
        case .bad: ("✗", EdenTheme.failInk)
        case .warn: ("!", EdenTheme.needsInk)
        }
        var words = [Word(text: tests.text, ink: EdenTheme.muted)]
        var spoken = ["Receipt: \(tests.text)"]
        if let cost = receipt.cost {
            words.append(Word(text: Money.text(cost), ink: EdenTheme.muted))
            spoken.append(Money.text(cost))
        }
        if let seconds = turn.seconds {
            words.append(Word(text: TurnTime.done(seconds), ink: EdenTheme.muted))
            spoken.append(TurnTime.doneSpoken(seconds))
        }
        if receipt.risk == "high" {
            words.append(Word(text: "High risk", ink: EdenTheme.needsInk))
            spoken.append("high risk" + (receipt.why.isEmpty ? "" : ": \(receipt.why)"))
        }
        return Parts(mark: mark, markInk: ink, words: words, spoken: spoken.joined(separator: ", "))
    }
}
