import SwiftUI

/// The iPhone's Changes (the 2026-11-11 redesign, 6A; mockup 06-changes-a-1): Turn or Session,
/// the turn's receipt with what it took, cost and ran on, then a short list of the changed
/// files (a dot that says whether you've reviewed it, its folder, what's left, its +/−), each
/// opening on its own screen (FileDiffScreen). Discard, Commit and Create PR along the bottom
/// of both. Discard is the old Undo all: only what you haven't kept, and it asks first.
struct ChangesFilesScreen: View {
    let id: Int
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: ChangesModel
    /// The file open on its own screen (its path).
    @State private var opened: String?
    @State private var confirmDiscard = false
    @State private var committing = false

    init(id: Int) {
        self.id = id
        _model = State(wrappedValue: ChangesModel(id: id))
    }

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let problem = model.problem { ProblemBanner(text: problem) }
                if let receipt = model.receipt { ReceiptCard(receipt: receipt, meta: true) }
                if let changes = model.changes {
                    if changes.files.isEmpty {
                        Text(changes.git ? "No changes in this view." : "This folder isn’t a git repository.")
                            .font(.eden(size: 15)).foregroundStyle(EdenTheme.muted)
                            .frame(maxWidth: .infinity).padding(24).edenCard(radius: 20)
                    } else {
                        filesBlock(changes)
                    }
                } else if model.problem == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            // (the mockup's row: its middle 26 pt below the clock's band, the receipt at 56)
            ChangesHeader(view: $model.view, back: { dismiss() })
                .padding(.top, 4)
                .background { GBarScrim(edge: .top) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                SaidToast(said: $model.said)
                ChangesBar(model: model, discard: { confirmDiscard = true }, commit: { committing = true })
            }
            .padding(.top, 6)
            .background { GBarScrim(edge: .bottom) }
        }
        .background(EdenBackground())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .leading) { EdgeSwipeBack { dismiss() } }
        .task(id: model.view) {
            model.attach(store)
            await model.load()
        }
        .navigationDestination(item: $opened) { path in
            FileDiffScreen(model: model, start: path)
        }
        .discardDialog(model: model, isPresented: $confirmDiscard)
        .sheet(isPresented: $committing) {
            CommitSheet(model: model).edenTextSize()
        }
    }

    private func filesBlock(_ changes: PhoneChanges) -> some View {
        let comments = model.comments
        let unkept = changes.unkeptHunks.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(changes.totalFiles) file\(changes.totalFiles == 1 ? "" : "s")")
                    .font(.eden(size: 15, weight: .semibold))
                    .foregroundStyle(EdenTheme.muted)
                Spacer(minLength: 8)
                LineCounts(added: changes.totalAdded, removed: changes.totalRemoved, size: 15, weight: .semibold)
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            // Lazy: a session can change hundreds of files.
            LazyVStack(spacing: 0) {
                ForEach(Array(changes.files.enumerated()), id: \.element.path) { index, file in
                    FileRow(file: model.shown(file), comments: comments.filter { $0.path == file.path }.count, divider: index > 0,
                            open: { opened = file.path },
                            review: { Task { await model.markReviewed(file.path) } })
                    .equatable()
                }
            }
            .clipShape(.rect(cornerRadius: 18, style: .continuous))
            .gGlass(RoundedRectangle(cornerRadius: 18, style: .continuous), shadowRadius: 12, shadowY: 8, shadowOpacity: 0.16)
            Text(unkept > 0 ? "Discard undoes the \(unkept) change\(unkept == 1 ? "" : "s") you haven’t kept." : "You’ve kept every change.")
                .font(.eden(size: 13))
                .foregroundStyle(EdenTheme.muted)
                .padding(.horizontal, 14)
            if changes.totalFiles > changes.files.count {
                Text("\(changes.totalFiles - changes.files.count) more on your Mac.")
                    .font(.eden(size: 13)).foregroundStyle(EdenTheme.muted).padding(.horizontal, 14)
            }
        }
    }
}

/// Back, "Changes", and Turn or Session (today's header, kept).
struct ChangesHeader: View {
    @Binding var view: String
    var back: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: back) {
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
        .padding(.horizontal, 14)
    }
}

/// "+14 −3" in the diff's green and red (a side with nothing isn't said: "+31").
struct LineCounts: View {
    var added: Int
    var removed: Int
    var size: CGFloat = 13
    /// (Semibold: thin digits, "−1", read as too faint to Apple's audit at medium.)
    var weight: Font.Weight = .semibold

    var body: some View {
        HStack(spacing: 4) {
            if added > 0 || removed == 0 { Text("+\(added)").foregroundStyle(EdenTheme.addedInk) }
            if removed > 0 { Text("−\(removed)").foregroundStyle(EdenTheme.removedInk) }
        }
        .font(.eden(size: size, weight: weight).monospacedDigit())
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(added) added, \(removed) removed")
    }
}

/// One changed file in the list: its dot (orange to review, green kept), its name and
/// folder, what's left to do, its +/− and a chevron. Equatable on what it shows.
struct FileRow: View, Equatable {
    var file: PhoneChanges.File
    var comments: Int
    var divider: Bool
    var open: () -> Void
    /// Mark reviewed (a long press, or VoiceOver's actions): keeps every change in it.
    var review: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: FileRow, b: FileRow) -> Bool {
        a.file == b.file && a.comments == b.comments && a.divider == b.divider
    }

    var body: some View {
        let _ = BodyCount.tick("FileRow")
        let state = FileState(file, comments: comments)
        let big = typeSize.isAccessibilitySize
        Button { if SwipeGuard.allowsTap() { open() } } label: {
            HStack(alignment: .center, spacing: 10) {
                VStack(spacing: 0) {
                    Circle().fill(state.dot.color).frame(width: 8, height: 8).padding(.top, 6.5)
                    Spacer(minLength: 0)
                }
                .frame(width: 8)
                VStack(alignment: .leading, spacing: 1) {
                    if big {
                        Text(file.name).font(.eden(size: 15, weight: .medium)).foregroundStyle(EdenTheme.ink)
                        if !file.folder.isEmpty { Text(file.folder).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted) }
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(file.name).font(.eden(size: 15, weight: .medium)).foregroundStyle(EdenTheme.ink)
                                .lineLimit(1).layoutPriority(1)
                            Text(file.folder).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted)
                                .lineLimit(1).truncationMode(.head)
                        }
                    }
                    StateLine(state: state).font(.eden(size: 13)).lineLimit(big ? nil : 1)
                    if big { LineCounts(added: file.added, removed: file.removed) }
                }
                Spacer(minLength: 8)
                if !big { LineCounts(added: file.added, removed: file.removed) }
                Image(systemName: "chevron.right")
                    .font(.eden(size: 13, weight: .semibold))
                    .foregroundStyle(EdenTheme.chevron)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 14)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(RowPress())
        // (on the button itself: a wrapping element made two buttons of each row, 2026-11-11)
        .accessibilityLabel("\(file.name)\(file.folder.isEmpty ? "" : " in \(file.folder)"). \(state.line). \(file.added) added, \(file.removed) removed.")
        .accessibilityHint("Opens its changes")
        .accessibilityActions {
            if state.dot == .toReview {
                Button("Mark reviewed", action: review)
            }
        }
        .contextMenu {
            if state.dot == .toReview {
                Button("Mark reviewed", systemImage: "checkmark.circle", action: review)
            }
        }
        .overlay(alignment: .top) {
            if divider {
                Rectangle().fill(EdenTheme.ink.opacity(0.14)).frame(height: 0.5).padding(.leading, 32).accessibilityHidden(true)
            }
        }
    }
}

/// A file's state in its colours: "New file" and the comments grey, what's left to review
/// orange-brown, "Kept" green.
struct StateLine: View {
    var state: FileState

    var body: some View {
        let words = Text(state.words).foregroundStyle(state.dot == .toReview ? EdenTheme.needsInk : state.dot == .reviewed ? EdenTheme.checkGreen : EdenTheme.muted)
        let lead = state.lead.isEmpty ? Text("") : Text("\(state.lead) · ").foregroundStyle(EdenTheme.muted)
        let more = state.comments.isEmpty ? Text("") : Text(" · \(state.comments)").foregroundStyle(EdenTheme.muted)
        Text("\(lead)\(words)\(more)")
    }
}

extension FileState.Dot {
    var color: Color {
        switch self {
        case .toReview: EdenTheme.orange
        case .reviewed: EdenTheme.green
        case .none: EdenTheme.chevron
        }
    }
}

/// A list row's press: the row's own grey under the finger.
struct RowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? EdenTheme.fill : .clear)
    }
}

/// Discard · Commit · Create PR, under both Changes screens (the mockups' bar: 1 : 1 : 1.32,
/// 50 pt tall; one above the other at the accessibility text sizes, so no word is cut).
struct ChangesBar: View {
    var model: ChangesModel
    var discard: () -> Void
    var commit: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let busy = model.busy
        let none = model.files.isEmpty
        // Create PR opens one from the session's branch, its commits too: it stays on once
        // everything is committed (Commit, then Create PR), off only where there's no git.
        let noBranch = model.changes.map { !$0.git } ?? true
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(BarRow(ratios: [1, 1, 1.32], spacing: 8, least: 50))
        layout {
            Button(action: discard) {
                Text("Discard")
                    .font(.eden(size: 15, weight: .semibold))
                    .foregroundStyle(EdenTheme.failInk)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(busy || model.unkept.isEmpty)
            .opacity(busy || model.unkept.isEmpty ? 0.5 : 1)
            .accessibilityHint("Undoes the changes you haven’t kept, after asking")
            Button(action: commit) {
                HStack(spacing: 6) {
                    CommitGlyph().stroke(EdenTheme.ink, style: StrokeStyle(lineWidth: 1.8, lineCap: .round)).frame(width: 16, height: 16)
                        .accessibilityHidden(true)
                    Text("Commit").font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 50)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(busy || none)
            .opacity(busy || none ? 0.5 : 1)
            .accessibilityLabel("Commit")
            Button { Task { await model.createPullRequest() } } label: {
                HStack(spacing: 6) {
                    PullRequestGlyph().stroke(EdenTheme.onInk, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .frame(width: 18, height: 18)
                        .accessibilityHidden(true)
                    Text("Create PR").font(.eden(size: 15, weight: .semibold))
                }
                .foregroundStyle(EdenTheme.onInk)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(EdenTheme.ink, in: .capsule)
            }
            .buttonStyle(PressScale(scale: 0.97))
            .disabled(busy || noBranch)
            .opacity(busy || noBranch ? 0.5 : 1)
            .accessibilityLabel("Create PR")
            .accessibilityHint("Drafts a pull request on your Mac and opens it")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }
}

/// Lays out views side by side in these width ratios, all as tall as the tallest wants
/// (never less than `least`).
struct BarRow: Layout {
    var ratios: [CGFloat]
    var spacing: CGFloat
    var least: CGFloat

    private func widths(_ total: CGFloat, _ count: Int) -> [CGFloat] {
        let used = Array(ratios.prefix(count)) + Array(repeating: 1, count: max(0, count - ratios.count))
        let room = max(0, total - spacing * CGFloat(max(0, count - 1)))
        let sum = used.reduce(0, +)
        return used.map { room * $0 / max(sum, 1) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        let heights = zip(subviews, widths(width, subviews.count)).map { view, w in
            view.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
        }
        return CGSize(width: width, height: max(least, heights.max() ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, w) in zip(subviews, widths(bounds.width, subviews.count)) {
            view.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: w, height: bounds.height))
            x += w + spacing
        }
    }
}

/// The commit mark: a line through a ring (the mockups' ic-commit).
struct CommitGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path(ellipseIn: CGRect(origin: p(5, 5), size: CGSize(width: 6 * s, height: 6 * s)))
        path.move(to: p(1, 8)); path.addLine(to: p(5, 8))
        path.move(to: p(11, 8)); path.addLine(to: p(15, 8))
        return path
    }
}

/// The pull request mark (the mockups' ic-pr, on its 24-point grid): two rings, a line down
/// from the first, and from the second a line up that turns back toward the first, arrowed.
struct PullRequestGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.addEllipse(in: CGRect(origin: p(3.4, 3.4), size: CGSize(width: 5.2 * s, height: 5.2 * s)))
        path.addEllipse(in: CGRect(origin: p(15.4, 15.4), size: CGSize(width: 5.2 * s, height: 5.2 * s)))
        path.move(to: p(6, 8.6)); path.addLine(to: p(6, 21))
        path.move(to: p(13, 6)); path.addLine(to: p(16, 6))
        path.addQuadCurve(to: p(18, 8), control: p(18, 6))
        path.addLine(to: p(18, 15.4))
        path.move(to: p(15.5, 3.5)); path.addLine(to: p(13, 6)); path.addLine(to: p(15.5, 8.5))
        return path
    }
}

/// What the Mac said last ("Undid 1 change.", "Committed 3f2a9c1: …"), for a few seconds
/// over the bar.
struct SaidToast: View {
    @Binding var said: String?

    var body: some View {
        if let said, !said.isEmpty {
            Text(said)
                .font(.eden(size: 13))
                .foregroundStyle(EdenTheme.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .gGlass(Capsule())
                .padding(.horizontal, 24)
                .transition(.opacity)
                .task(id: said) {
                    try? await Task.sleep(for: .seconds(5))
                    if self.said == said { withAnimation { self.said = nil } }
                }
        }
    }
}

/// Back with a swipe from the left edge, as every pushed iPhone screen goes: with the
/// navigation bar hidden, the system's own edge swipe is off. (12 pt: narrower than the
/// screens' 14 pt margin, so it never takes a tap meant for the back button, a row or a card.)
struct EdgeSwipeBack: View {
    var back: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 12)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .highPriorityGesture(
                DragGesture(minimumDistance: 10)
                    .onEnded { value in
                        if value.translation.width > 80 || value.predictedEndTranslation.width > 180 { back() }
                    }
            )
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

extension View {
    /// Discard's question (today's Undo all, with its confirmation): only what isn't kept.
    func discardDialog(model: ChangesModel, isPresented: Binding<Bool>) -> some View {
        confirmationDialog("Undo every change in this view that you haven’t kept?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Discard \(model.unkept.count) change\(model.unkept.count == 1 ? "" : "s")", role: .destructive) {
                Task { await model.discard() }
            }
        }
    }
}

/// Commit: the session's changes with a message (yours, or one your Mac writes on a tap).
struct CommitSheet: View {
    var model: ChangesModel
    @State private var draft = DraftText()
    @State private var writing = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("CommitSheet")
        let changes = model.changes
        let unkept = model.unkept.count
        // (scrolls: at the largest text sizes, with the keyboard up, it's taller than the sheet)
        ScrollView {
        VStack(alignment: .leading, spacing: 12) {
            Text("Commit").font(.eden(size: 17, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                .accessibilityAddTraits(.isHeader)
            if let changes {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(model.view == "turn" ? "This turn’s changes" : "This session’s changes"): \(changes.totalFiles) file\(changes.totalFiles == 1 ? "" : "s") · +\(changes.totalAdded) −\(changes.totalRemoved)")
                        .font(.eden(size: 13).monospacedDigit()).foregroundStyle(EdenTheme.muted)
                    if unkept > 0 {
                        Text("The \(unkept) change\(unkept == 1 ? "" : "s") you haven’t kept go in too.")
                            .font(.eden(size: 13)).foregroundStyle(EdenTheme.needsInk)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            CommitMessageField(draft: draft)
            Button {
                writing = true
                Task {
                    if let text = await model.writeMessage() { draft.text = text }
                    writing = false
                }
            } label: {
                HStack(spacing: 6) {
                    if writing { ProgressView().controlSize(.small) } else { Image(systemName: "sparkles").accessibilityHidden(true) }
                    Text(writing ? "Writing…" : "Write it for me")
                }
                .font(.eden(size: 15))
                .frame(minHeight: 44)
            }
            .buttonStyle(.glass)
            .disabled(writing)
            .accessibilityHint("Your Mac writes a message for these changes")
            // (one above the other at the accessibility sizes, each the sheet's width: side by
            // side their words broke)
            let stacked = typeSize.isAccessibilitySize
            let buttons = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout())
            buttons {
                Button { dismiss() } label: {
                    Text("Cancel").frame(maxWidth: stacked ? .infinity : nil)
                }
                .buttonStyle(.glass)
                .controlSize(.large)
                if !stacked { Spacer() }
                Button {
                    let message = draft.text
                    Task { if await model.commit(message: message) { dismiss() } }
                } label: {
                    Text(model.busy ? "Committing…" : "Commit").frame(maxWidth: stacked ? .infinity : nil)
                }
                .buttonStyle(.glassProminent).tint(EdenTheme.accentFill)
                .controlSize(.large)
                .accessibilityIdentifier("commit-now")
                .disabled(draft.empty || model.busy)
            }
        }
        .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.medium, .large])
    }
}

/// Words as they're typed (a commit message, a line comment): only the field watches them (a
/// key redraws the field alone); the sheet hears only whether there are any.
@Observable
final class DraftText {
    var text = "" {
        didSet {
            let none = text.trimmed.isEmpty
            if none != empty { empty = none }
        }
    }
    private(set) var empty = true
}

struct CommitMessageField: View {
    @Bindable var draft: DraftText
    @FocusState private var focused: Bool

    var body: some View {
        let _ = BodyCount.tick("CommitMessageField")
        return TextField("Commit message", text: $draft.text, axis: .vertical)
            .lineLimit(3...8)
            .focused($focused)
            .padding(12)
            .background(EdenTheme.fill, in: .rect(cornerRadius: 14))
            .accessibilityLabel("Commit message")
    }
}
