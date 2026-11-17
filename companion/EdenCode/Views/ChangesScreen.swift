import SwiftUI

/// What a session changed. On the iPhone (compact width) a list of the changed files, then each
/// file on its own screen (the 2026-11-11 redesign, 6A: ChangesFilesScreen); on an iPad at full
/// width the stack of file cards it always had (ChangesStack), unchanged.
struct ChangesScreen: View {
    let id: Int
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        if width == .regular {
            ChangesStack(id: id)
        } else {
            ChangesFilesScreen(id: id)
        }
    }
}

/// What a session changed (PhoneChanges mockup), as the iPad shows it: Turn or Session, the
/// turn's receipt, each file's hunks with Keep, Undo and a comment on a line (a tap on the
/// line), Read aloud, and Undo all / Open pull request at the bottom.
struct ChangesStack: View {
    let id: Int
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var view = "turn"
    @State private var changes: PhoneChanges?
    @State private var receipt: PhoneReceipt?
    @State private var problem: String?
    @State private var said: String?
    @State private var busy = false
    @State private var commenting: CommentTarget?
    @State private var confirmUndoAll = false
    private let speaker = Speaker.shared

    struct CommentTarget: Identifiable {
        var path: String
        var line: PhoneChanges.Line
        var id: String { "\(path):\(line.index)" }
    }

    var body: some View {
        ScrollView {
            // Lazy, the files and their lines alike: a session's view can hold 20,000 lines.
            LazyVStack(alignment: .leading, spacing: 12) {
                header
                if let problem { ProblemBanner(text: problem) }
                if let said { Text(said).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted).padding(.horizontal, 4) }
                if let receipt { ReceiptCard(receipt: receipt) }
                if let changes {
                    if changes.files.isEmpty {
                        Text(changes.git ? "No changes in this view." : "This folder isn’t a git repository.")
                            .font(.subheadline).foregroundStyle(EdenTheme.muted)
                            .frame(maxWidth: .infinity).padding(24).edenCard(radius: 20)
                    }
                    ForEach(changes.files) { file in
                        FileCard(file: file, busy: busy, speaking: speaker.speaking == "f\(file.path)",
                                 onKeep: { hunk in act([hunk.id], hunk.kept ? "unkeep" : "keep") },
                                 onUndo: { hunk in act([hunk.id], "undo") },
                                 onComment: { line in commenting = CommentTarget(path: file.path, line: line) },
                                 onRead: { speaker.toggle(Speaker.spoken(file: file), id: "f\(file.path)") })
                            .equatable()
                    }
                } else if problem == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 90)
        }
        .scrollDismissesKeyboard(.interactively)
        .statusBarScrim()
        .background(EdenBackground())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) { footer }
        // Back with a swipe from the left edge, as every pushed iPhone screen goes: with the
        // navigation bar hidden, the system's own edge swipe is off (2026-11-11: it did nothing).
        .overlay(alignment: .leading) {
            Color.clear
                .frame(width: 20)
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 10)
                        .onEnded { value in
                            if value.translation.width > 80 || value.predictedEndTranslation.width > 180 { dismiss() }
                        }
                )
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .task(id: view) { await load() }
        .sheet(item: $commenting) { target in
            CommentSheet(path: target.path, line: target.line) { text in
                Task { await comment(target, text) }
            }
            .presentationDetents([.height(260)])
            .edenTextSize()
        }
        .confirmationDialog("Undo every change in this view that you haven’t kept?", isPresented: $confirmUndoAll, titleVisibility: .visible) {
            Button("Undo all", role: .destructive) { act(changes?.unkeptHunks ?? [], "undo") }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.eden(size: 16, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to session")
            Text("Changes").font(.eden(size: 22, weight: .bold)).foregroundStyle(EdenTheme.ink)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Picker("Which changes", selection: $view) {
                Text("Turn").tag("turn")
                Text("Session").tag("session")
            }
            .pickerStyle(.segmented)
            .frame(width: 150)
        }
        .padding(.top, 8)
    }

    private var footer: some View {
        TwoButtons(ratio: 1.4) {
            Button { confirmUndoAll = true } label: {
                Text("Undo all").font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(busy || (changes?.unkeptHunks.isEmpty ?? true))
        } second: {
            Button { openPR() } label: {
                Text("Open pull request").font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.onInk)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(EdenTheme.ink, in: .capsule)
            }
            .buttonStyle(PressScale(scale: 0.97))
            .disabled(busy || (changes?.files.isEmpty ?? true))
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func load() async {
        guard let backend = store.backend else { return }
        do {
            async let found = backend.changes(id: id, view: view)
            async let receipts = try? backend.receipts(id: id)
            changes = try await found
            receipt = await receipts?.receipts.last
            problem = nil
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    private func act(_ hunks: [String], _ action: String) {
        guard let backend = store.backend, !hunks.isEmpty else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await backend.hunk(id: id, hunks: hunks, action: action, view: view)
                if let found = result.changes { changes = found }
                said = result.said.isEmpty ? nil : result.said
                UIAccessibility.post(notification: .announcement, argument: action == "undo" ? (result.said.isEmpty ? "Undone" : result.said) : action == "keep" ? "Kept" : "Not kept")
            } catch {
                problem = EdenCodeProblem.describe(error)
            }
        }
    }

    private func comment(_ target: CommentTarget, _ text: String) async {
        guard let backend = store.backend else { return }
        let comment = PhoneComment(path: target.path, line: target.line.number, side: target.line.kind == .removed ? "o" : nil,
                                   excerpt: target.line.text.trimmed, text: text)
        do {
            _ = try await backend.comment(id: id, comments: [comment])
            said = "Sent your comment to the session."
        } catch {
            problem = EdenCodeProblem.describe(error)
        }
    }

    private func openPR() {
        guard let backend = store.backend else { return }
        busy = true
        said = "Writing the pull request…"
        Task {
            defer { busy = false }
            do {
                let result = try await backend.openPullRequest(id: id)
                said = result.said
            } catch {
                said = nil
                problem = EdenCodeProblem.describe(error)
            }
        }
    }
}

/// The turn's proof: risk, and a grid of what was checked; on the iPhone (meta) also what the
/// turn took, cost and ran on ("6 min · $0.38 · Opus 5.5").
struct ReceiptCard: View {
    var receipt: PhoneReceipt
    var meta = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Receipt").font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                Spacer()
                Text(receipt.riskLabel)
                    .font(.eden(size: 12, weight: .semibold))
                    .foregroundStyle(riskInk)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(riskInk.opacity(0.16), in: .capsule)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: typeSize.isAccessibilitySize ? 1 : 2),
                      alignment: .leading, spacing: 6) {
                ForEach(receipt.rows, id: \.self) { row in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(row.mark == .good ? "✓" : row.mark == .bad ? "✗" : "•")
                            .fontWeight(.semibold)  // (Thin marks read as too faint to Apple's audit.)
                            .foregroundStyle(row.mark == .good ? EdenTheme.checkGreen : row.mark == .bad ? EdenTheme.failInk : EdenTheme.needsInk)
                        Text(row.text).foregroundStyle(EdenTheme.ink).lineLimit(2)
                    }
                    .font(.eden(size: 13))
                }
            }
            if !receipt.why.isEmpty && receipt.risk != "low" {
                Text("Why: \(receipt.why)").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
            }
            if meta && !receipt.meta.isEmpty {
                Text(receipt.meta)
                    .font(.eden(size: 12).monospacedDigit())
                    .foregroundStyle(EdenTheme.muted)
                    .padding(.top, 2)
            }
        }
        .padding(14)
        .edenCard(radius: 20)
        .accessibilityElement(children: .combine)
    }

    private var riskInk: Color {
        switch receipt.risk {
        case "high": EdenTheme.failInk
        case "medium": EdenTheme.needsInk
        default: Color(light: 0x1B5E2C, dark: 0x30D158)
        }
    }
}

/// One file's hunks. Equatable on what it shows (its actions do the same each time), so Keep
/// or Undo draws again only the file it changed, and its lines only when they changed.
struct FileCard: View, Equatable {
    var file: PhoneChanges.File
    var busy: Bool
    var speaking: Bool
    var onKeep: (PhoneChanges.Hunk) -> Void
    var onUndo: (PhoneChanges.Hunk) -> Void
    var onComment: (PhoneChanges.Line) -> Void
    var onRead: () -> Void

    static func == (a: FileCard, b: FileCard) -> Bool {
        a.file == b.file && a.busy == b.busy && a.speaking == b.speaking
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(file.path).font(.eden(size: 12, design: .monospaced)).foregroundStyle(EdenTheme.ink).lineLimit(1).truncationMode(.head)
                Spacer()
                Text("+\(file.added) −\(file.removed)").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                Button(action: onRead) {
                    Image(systemName: speaking ? "stop.fill" : "speaker.wave.2").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -12)
                .padding(.trailing, -12)
                .accessibilityLabel(speaking ? "Stop reading" : "Read this change aloud")
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider().overlay(EdenTheme.divider)
            if file.sensitive {
                note("Credentials: changed, lines withheld.")
            } else if file.binary {
                note("A binary file changed.")
            } else if file.omitted {
                note("Too big to show here: open it on your Mac.")
            }
            ForEach(file.hunks) { hunk in
                VStack(alignment: .leading, spacing: 0) {
                    HunkLines(lines: hunk.lines, onComment: onComment)
                        .equatable()
                    if hunk.cut > 0 { note("\(hunk.cut) more lines on your Mac.") }
                    if hunk.kept {
                        // (A 44 pt target: it was its words' height, 16 pt.)
                        Button { onKeep(hunk) } label: {
                            Label("Kept", systemImage: "checkmark")
                                .font(.eden(size: 13)).foregroundStyle(EdenTheme.checkGreen)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                        .accessibilityHint("Tap to un-keep")
                    } else {
                        HStack(spacing: 8) {
                            Button { onKeep(hunk) } label: {
                                Text("Keep").font(.eden(size: 15, weight: .semibold)).foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, minHeight: 40).background(EdenTheme.accentFill, in: .capsule)
                            }
                            Button { onUndo(hunk) } label: {
                                Text("Undo").font(.eden(size: 15)).foregroundStyle(EdenTheme.ink)
                                    .frame(maxWidth: .infinity, minHeight: 40).background(EdenTheme.fill, in: .capsule)
                            }
                            Button { if let line = hunk.lines.first(where: { $0.kind != .context }) ?? hunk.lines.first { onComment(line) } } label: {
                                Image(systemName: "text.bubble").font(.eden(size: 15)).foregroundStyle(EdenTheme.ink)
                                    .frame(width: 40, height: 40).background(EdenTheme.fill, in: .circle)
                            }
                            .accessibilityLabel("Comment on this change")
                        }
                        .buttonStyle(PressScale(scale: 0.97))
                        .disabled(busy)
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Change \(hunk.n)")
                    }
                }
            }
        }
        .background(EdenTheme.card.opacity(1.1), in: .rect(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(EdenTheme.cardRim, lineWidth: 1))
        .clipShape(.rect(cornerRadius: 20))
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted).padding(.horizontal, 14).padding(.vertical, 8)
    }
}

/// A hunk's lines (a tap on one comments on it): lazy, made only near the screen, and drawn
/// again only when the lines themselves change.
struct HunkLines: View, Equatable {
    var lines: [PhoneChanges.Line]
    var onComment: (PhoneChanges.Line) -> Void

    static func == (a: HunkLines, b: HunkLines) -> Bool { a.lines == b.lines }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(lines) { line in
                Button { onComment(line) } label: { DiffLine(line: line) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Comment on this line")
            }
        }
    }
}

struct DiffLine: View {
    var line: PhoneChanges.Line

    var body: some View {
        Text("\(prefix) \(line.text)")
            .font(.eden(size: 11.5, design: .monospaced))
            .lineSpacing(4)
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 2)
            .background(background)
            .accessibilityLabel("\(line.kind == .added ? "Added" : line.kind == .removed ? "Removed" : "Line") \(String(line.number)): \(line.text)")
    }

    private var prefix: String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        case .context: " "
        }
    }

    private var ink: Color {
        switch line.kind {
        case .added: EdenTheme.addedInk
        case .removed: EdenTheme.removedInk
        case .context: EdenTheme.ink2
        }
    }

    private var background: Color {
        switch line.kind {
        case .added: EdenTheme.addedBG
        case .removed: EdenTheme.removedBG
        case .context: .clear
        }
    }
}

/// A comment on one line. Only the field watches the words as they're typed (a key redraws
/// the field alone, never the sheet: DraftText); the sheet hears only whether there are any.
struct CommentSheet: View {
    var path: String
    var line: PhoneChanges.Line
    var send: (String) -> Void
    @State private var draft = DraftText()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        let _ = BodyCount.tick("CommentSheet")
        // On the iPhone at the accessibility sizes the two buttons stand one above the other,
        // each the sheet's width: side by side they broke their words ("Can-cel"). Send comes
        // first there: under the field, it stays above the keyboard (Cancel, or a swipe down,
        // under it). (The iPad's sheet is as it was.)
        let stacked = typeSize.isAccessibilitySize && width == .compact
        let buttons = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout())
        let cancel = Button { dismiss() } label: {
            Text("Cancel").frame(maxWidth: stacked ? .infinity : nil)
        }
        .buttonStyle(.glass)
        let sendIt = Button {
            send(draft.text.trimmed)
            dismiss()
        } label: {
            Text("Send to session").frame(maxWidth: stacked ? .infinity : nil)
        }
        .buttonStyle(.glassProminent).tint(EdenTheme.accentFill)
        .disabled(draft.empty)
        VStack(alignment: .leading, spacing: 12) {
            Text("\((path as NSString).lastPathComponent):\(String(line.number))").font(.eden(size: 13, design: .monospaced)).foregroundStyle(EdenTheme.muted)
            DiffLine(line: line).clipShape(.rect(cornerRadius: 8))
            CommentField(draft: draft)
            buttons {
                if stacked {
                    sendIt
                    cancel
                } else {
                    cancel
                    Spacer()
                    sendIt
                }
            }
        }
        .padding(20)
    }
}

/// The comment's field, focused as the sheet opens.
struct CommentField: View {
    @Bindable var draft: DraftText
    @FocusState private var focused: Bool

    var body: some View {
        let _ = BodyCount.tick("CommentField")
        TextField("What should change here?", text: $draft.text, axis: .vertical)
            .lineLimit(2...4)
            .focused($focused)
            .padding(12)
            .background(EdenTheme.fill, in: .rect(cornerRadius: 14))
            .onAppear { focused = true }
    }
}
