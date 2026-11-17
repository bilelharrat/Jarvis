import SwiftUI

/// One changed file on its own screen (the 2026-11-11 redesign, 6A; mockup 06-changes-a-2): the
/// session's header (back, the file and what's left to do, Read aloud), the file's diff with
/// line numbers in EdenTheme's added and removed colours, the owner's comments under their
/// lines (a tap on a line comments), Keep or Undo under each change, the unchanged lines
/// between changes folded until asked for. A swipe (or the hint) goes to the next file; the
/// next one's card shows at the right edge. The same bar as the list: Discard, Commit,
/// Create PR.
///
/// Big diffs stay smooth: each file's rows are lazy and come a page at a time, each page of
/// the pager is made only near the screen, and a row is drawn again only when it changed.
struct FileDiffScreen: View {
    let model: ChangesModel
    @State private var current: String?
    @State private var confirmDiscard = false
    @State private var committing = false
    /// The bars' heights over the pages (the pages scroll under them): the header's grows with
    /// the text size, so the card starts under it, never behind it.
    @State private var topBar: CGFloat = 55
    @State private var bottomBar: CGFloat = 150
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private let speaker = Speaker.shared

    init(model: ChangesModel, start: String) {
        self.model = model
        _current = State(initialValue: start)
    }

    private var files: [PhoneChanges.File] { model.files }
    private var index: Int? { files.firstIndex { $0.path == current } }
    private var file: PhoneChanges.File? { index.map { files[$0] } }

    var body: some View {
        @Bindable var model = model
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        #endif
        GeometryReader { geo in
            pager(width: geo.size.width)
        }
        .background(EdenBackground())
        .overlay(alignment: .top) {
            header
                .padding(.top, 5)
                .padding(.bottom, 6)
                .background { GBarScrim(edge: .top) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { topBar = $0 }
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 12) {
                SaidToast(said: $model.said)
                if let problem = model.problem {
                    Text(problem).font(.eden(size: 13)).foregroundStyle(EdenTheme.ink)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(EdenTheme.orange.opacity(0.18), in: .rect(cornerRadius: 14))
                        .padding(.horizontal, 14)
                }
                if files.count > 1, let index { swipeHint(index) }
                ChangesBar(model: model, discard: { confirmDiscard = true }, commit: { committing = true })
            }
            .padding(.top, 8)
            .background { GBarScrim(edge: .bottom) }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomBar = $0 }
        }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .overlay(alignment: .leading) { EdgeSwipeBack { dismiss() } }
        .onChange(of: files.map(\.path)) { was, paths in
            // The file shown went (all of it undone, or committed): the nearest one, or back
            // to the list when none is left.
            guard let current, !paths.contains(current) else { return }
            if paths.isEmpty { dismiss() } else { self.current = Self.nearest(to: current, was: was, now: paths) }
        }
        .sheet(item: $model.commenting) { target in
            // (scrolls, and opens tall, at the accessibility text sizes: its words stay whole)
            ScrollView {
                CommentSheet(path: target.path, line: target.line) { text in
                    Task { await model.comment(path: target.path, line: target.line, text: text) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(260)])
            .edenTextSize()
        }
        .discardDialog(model: model, isPresented: $confirmDiscard)
        .sheet(isPresented: $committing) { CommitSheet(model: model).edenTextSize() }
    }

    // MARK: - The pages

    private func pager(width: CGFloat) -> some View {
        let page = max(200, width - 28)
        #if DEBUG
        if FilePage.explain { print("EDENWHY pager width=\(width) top=\(topBar) bottom=\(bottomBar)") }
        #endif
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(files) { file in
                    FilePage(model: model, file: model.shown(file), top: topBar + 6, bottom: bottomBar + 12)
                        .equatable()
                        .frame(width: page)
                        .id(file.path)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        // (Centred: the page in the middle is the one shown, never a neighbour's edge peeking
        // in; with equal margins a centred page sits 14 pt from each side, as the mockup has.)
        .scrollPosition(id: $current, anchor: .center)
        .contentMargins(.horizontal, 14, for: .scrollContent)
        .scrollIndicators(.hidden)
    }

    private func step(_ by: Int) {
        guard let index, files.indices.contains(index + by) else { return }
        withAnimation(.snappy) { current = files[index + by].path }
    }

    /// The file to show once `gone` has left the list: the one after it that's still there
    /// (it slid into its place), else the nearest one before it.
    nonisolated static func nearest(to gone: String, was: [String], now paths: [String]) -> String? {
        guard let at = was.firstIndex(of: gone) else { return paths.first }
        return was[(at + 1)...].first(where: paths.contains) ?? was[..<at].last(where: paths.contains) ?? paths.first
    }

    // MARK: - The header: back, the file, Read aloud

    private var header: some View {
        HStack(spacing: 10) {
            CircleIconButton(symbol: "chevron.left", size: 18, label: "Back to the files") { dismiss() }
            titlePill
                .layoutPriority(1)
            let speaking = file.map { speaker.speaking == "f\($0.path)" } ?? false
            CircleIconButton(symbol: speaking ? "stop.fill" : "speaker.wave.2", size: 17,
                             label: speaking ? "Stop reading" : "Read this file aloud") {
                if let file { speaker.toggle(Speaker.spoken(file: model.shown(file)), id: "f\(file.path)") }
            }
        }
        .padding(.horizontal, 16)
    }

    private var titlePill: some View {
        let state = file.map { FileState($0) }
        let big = typeSize.isAccessibilitySize
        return VStack(spacing: 0) {
            Text(file?.name ?? "Changes")
                .font(.eden(size: 15, weight: .semibold))
                .foregroundStyle(EdenTheme.ink)
                .lineLimit(big ? 2 : 1)
                .multilineTextAlignment(.center)
                .frame(maxWidth: big ? nil : 200)
            if let state {
                HStack(spacing: 5) {
                    Circle().fill(state.dot.color).frame(width: 6, height: 6)
                    Text(state.dot == .toReview ? state.words : state.line).font(.eden(size: 11)).lineLimit(big ? 2 : 1)
                }
                .foregroundStyle(state.dot == .toReview ? GStatus.ink(.needsYou) : state.dot == .reviewed ? EdenTheme.checkGreen : EdenTheme.muted)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: 44)
        .gGlass(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        // (on the title, not the whole screen: there they landed on the card's first line)
        .accessibilityAction(named: "Next file") { step(1) }
        .accessibilityAction(named: "Previous file") { step(-1) }
    }

    // MARK: - The swipe hint: page dots, the next file's name

    private func swipeHint(_ index: Int) -> some View {
        let last = index == files.count - 1
        let other = files[last ? index - 1 : index + 1]
        let big = typeSize.isAccessibilitySize
        return Button { if SwipeGuard.allowsTap() { step(last ? -1 : 1) } } label: {
            HStack(spacing: 9) {
                if last {
                    Image(systemName: "chevron.left").font(.eden(size: 11, weight: .semibold)).foregroundStyle(EdenTheme.chevron)
                }
                if big {
                    // (no room for the dots: the words, whole)
                } else if files.count <= 7 {
                    HStack(spacing: 5) {
                        ForEach(files.indices, id: \.self) { i in
                            Circle().fill(i == index ? EdenTheme.ink : EdenTheme.ink.opacity(0.22)).frame(width: 6, height: 6)
                        }
                    }
                } else {
                    Text("\(index + 1) of \(files.count)").font(.eden(size: 13).monospacedDigit()).foregroundStyle(EdenTheme.muted)
                }
                Text("\(Text(last ? "Swipe back for " : "Swipe for ").foregroundStyle(EdenTheme.muted))\(Text(other.name).fontWeight(.medium).foregroundStyle(EdenTheme.ink))")
                    .font(.eden(size: 13))
                    .lineLimit(big ? 3 : 1)
                if !last {
                    Image(systemName: "chevron.right").font(.eden(size: 11, weight: .semibold)).foregroundStyle(EdenTheme.chevron)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 12)
            .padding(.vertical, big ? 8 : 0)
            .frame(minHeight: 36)
            .modifier(HintGlass(rounded: big))
            .padding(.horizontal, big ? 14 : 0)
            // (a 44 pt target that takes up the capsule's 36: 12 pt over the bar, as drawn)
            .frame(minHeight: 44)
            .contentShape(.rect)
            .padding(.vertical, -4)
        }
        .buttonStyle(PressScale(scale: 0.97))
        .accessibilityLabel(last ? "Previous file, \(other.name)" : "Next file, \(other.name)")
        .accessibilityValue("File \(index + 1) of \(files.count)")
    }
}

/// A 44 pt round glass control with an SF Symbol (the file screen's back and Read aloud).
struct CircleIconButton: View {
    var symbol: String
    var size: CGFloat
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.eden(size: size, weight: .medium))
                .foregroundStyle(EdenTheme.ink)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(PressScale(scale: 0.94))
        .gGlass(Circle(), interactive: true)
        .accessibilityLabel(label)
    }
}

/// One file's page: its card of rows, scrolling on its own; its rows come lazily, a page at a
/// time. A Keep in one file leaves the other pages alone, and in its own file draws again only
/// the rows it changed. iOS 27 draws a view again unless the values it holds are the same in
/// memory, byte for byte: it doesn't ask ==, a string or an array decoded again is new storage
/// even when it says the same, an enum with words in it never compares the same, and the
/// padding between a one-byte value and the next is compared too (measured 2026-11-11). So:
/// a page holds only its room and its file (its comments, opened lines and rows made so far it
/// reads from the model, which tells it when they change: no @State, whose bytes iOS keeps as
/// it likes), its rows are small views of plain values, one-byte values come last (here, in
/// File, in SentComment), and the model keeps what didn't change in the same storage
/// (ChangesSharing, comments(on:)).
struct FilePage: View, Equatable {
    /// The model itself, not from the environment: a view that reads an object from the
    /// environment is drawn again whenever the environment changes, and a scroll view's
    /// changes as its content moves.
    let model: ChangesModel
    /// Room left over the card and under it for the bars (they grow with the text size).
    var top: CGFloat
    var bottom: CGFloat
    /// (Last: its flags end the page's values, with no gap after them.)
    var file: PhoneChanges.File

    init(model: ChangesModel, file: PhoneChanges.File, top: CGFloat, bottom: CGFloat) {
        self.model = model
        self.top = top
        self.bottom = bottom
        self.file = file
    }

    /// Rows made at first, and more each time the last one nears the screen.
    static let page = 1000

    #if DEBUG
    /// For the speed tests: say why each page and row is drawn again (SwiftUI's own words).
    static var explain = false
    #endif

    /// (For an iOS that asks: iOS 27 compares what the page holds instead.)
    nonisolated static func == (a: FilePage, b: FilePage) -> Bool {
        #if DEBUG
        MainActor.assumeIsolated { BodyCount.tick("FilePage==") }
        #endif
        return a.file == b.file && a.top == b.top && a.bottom == b.bottom
    }

    var body: some View {
        let _ = BodyCount.tick("FilePage")
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        let _ = FilePage.explain ? print("EDENWHY FilePage \(file.path) top=\(top) bottom=\(bottom)") : ()
        #endif
        let opened = model.opened[file.path] ?? [:]
        let rows = DiffRows.rows(file, comments: model.comments(on: file.path), opened: opened)
        let shown = model.rowsMade(file.path)
        let numbers = DiffNumberColumn(file: file, opened: opened)
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) {
                FileTop(file: file)
                if file.omitted && file.hunks.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Getting the whole file…").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
                ForEach(rows.prefix(shown)) { row in
                    rowView(row, width: numbers.width)
                }
                if rows.count > shown {
                    // The next page of rows, made as this nears the screen (nothing spins: the
                    // rows are here already, only not made yet).
                    Color.clear
                        .frame(height: 1)
                        .onAppear { model.makeMoreRows(file.path, than: shown) }
                        .accessibilityHidden(true)
                } else if file.toReview > 0 {
                    // At the file's end: every change left kept at once (its dot goes green).
                    MarkReviewedRow(model: model, path: file.path, left: file.toReview)
                }
            }
            .background(EdenTheme.card, in: .rect(cornerRadius: 20, style: .continuous))
            .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 20, style: .continuous))
            .clipShape(.rect(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(EdenTheme.cardRim, lineWidth: 1))
            .padding(.top, top)
            .padding(.bottom, bottom)
        }
        .scrollIndicators(.hidden)
        .task(id: "\(file.path):\(file.omitted && file.hunks.isEmpty)") {
            if file.omitted && file.hunks.isEmpty { await model.fetchWhole(file) }
        }
    }

    /// One row (DiffRow) as the small view of its kind, holding the row's plain values: a view
    /// that held the DiffRow itself was drawn again whenever its page was (iOS can't tell two
    /// such enums with words in them are the same: every line of a file for one Keep).
    @ViewBuilder
    private func rowView(_ row: DiffRow, width: CGFloat) -> some View {
        switch row {
        case .note(_, let text): DiffNoteRow(text: text)
        case .cut(_, let count): DiffCutRow(count: count)
        case .header(_, let title, let line): DiffHeaderRow(title: title, line: line)
        case .line(_, let line, let commented):
            DiffLineRow(model: model, path: file.path, width: width, text: line.text, index: line.index, number: line.number,
                        kind: line.kind, commented: commented)
        case .comment(let comment): CommentBubble(comment: comment)
        case .actions(let hunk, let n, let hint): DiffActionsRow(model: model, hunk: hunk, n: n, hint: hint)
        case .kept(let hunk, _): DiffKeptRow(model: model, hunk: hunk)
        case .fold(let start, let count): DiffFoldRow(model: model, path: file.path, start: start, count: count)
        }
    }
}

/// How wide the line numbers' column is: the mockup's 31 pt, wider for numbers past three
/// digits, scaled with the text size.
struct DiffNumberColumn {
    var width: CGFloat

    init(file: PhoneChanges.File, opened: [Int: [String]]) {
        let last = file.hunks.map { max($0.newEnd, $0.oldStart + $0.lines.count) }.max() ?? 0
        let digits = String(max(last, opened.keys.max() ?? 0)).count
        width = max(DiffMetrics.scaled(31), CGFloat(digits) * DiffMetrics.charWidth + DiffMetrics.scaled(7))
    }
}

/// The diff's monospaced type at the owner's text size: 11.5 pt SF Mono, 0.3 pt apart.
enum DiffMetrics {
    static func scaled(_ points: CGFloat) -> CGFloat { EdenType.scaled(points) }

    /// One character's advance, for a wrapped line's indent.
    static var charWidth: CGFloat {
        let size = scaled(11.5)
        if let known = widths[size] { return known }
        let font = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let width = ("0" as NSString).size(withAttributes: [.font: font]).width + 0.3
        widths[size] = width
        return width
    }

    nonisolated(unsafe) private static var widths: [CGFloat: CGFloat] = [:]
}

/// The card's first line: the file's path and its +/−.
struct FileTop: View {
    var file: PhoneChanges.File
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            Text(file.path)
                .font(.eden(size: 12, design: .monospaced))
                .tracking(0.2)
                .foregroundStyle(EdenTheme.ink)
                // (Whole at the accessibility sizes: "…/share.js" at AX5.)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                .truncationMode(.head)
                .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
                .frame(maxWidth: .infinity, alignment: .leading)
            LineCounts(added: file.added, removed: file.removed)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(file.path), \(file.added) added, \(file.removed) removed")
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - The rows (one small view for each kind of DiffRow)
//
// Each holds plain values only (its words, its line, the model its taps go to; no closures), so
// a row that shows the same holds the same bytes and isn't drawn again (see FilePage). The
// model's busy is read only by the rows that show Keep, Undo or Kept, a fold's opening by the
// fold: a Keep's busy moment draws those again, never every line on the screen. Each counts as a
// "DiffRowView" for the speed tests.

/// A file's note ("Credentials: changed, lines withheld.").
struct DiffNoteRow: View {
    var text: String

    var body: some View {
        let _ = BodyCount.tick("DiffRowView")
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        #endif
        Text(text).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "1200 more lines on your Mac." under a change the Mac cut short.
struct DiffCutRow: View {
    var count: Int

    var body: some View {
        let _ = BodyCount.tick("DiffRowView")
        Text(DiffRow.cutWords(count)).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A change's header: what it's in ("async function share(chat)") and its line.
struct DiffHeaderRow: View {
    var title: String
    var line: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("DiffRowView")
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        let _ = FilePage.explain ? print("EDENWHY DiffHeaderRow \(line)") : ()
        #endif
        HStack(spacing: 8) {
            Text(title)
                .font(.eden(size: 11.5, design: .monospaced))
                .tracking(0.2)
                .foregroundStyle(EdenTheme.muted)
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            // (A line number as code has it, "Line 2851": an Int in a localized string is
            // grouped, "2,851".)
            Text("Line \(String(line))").font(.eden(size: 12).monospacedDigit()).foregroundStyle(EdenTheme.muted)
        }
        .padding(.vertical, 7)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .background(EdenTheme.ink.opacity(0.045))
        .overlay(alignment: .top) { Hairline() }
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title.isEmpty ? "A change at line \(String(line))" : "\(title), line \(String(line))")
        .accessibilityAddTraits(.isHeader)
    }
}

/// One numbered line; a tap comments on it. (The line's values one by one, its one-byte ones
/// last: a PhoneChanges.Line held whole left a gap after its kind, see FilePage.)
struct DiffLineRow: View {
    let model: ChangesModel
    var path: String
    var width: CGFloat
    var text: String
    var index: Int
    var number: Int
    var kind: PhoneChanges.Line.Kind
    var commented: Bool

    var body: some View {
        let _ = BodyCount.tick("DiffRowView")
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        let _ = FilePage.explain ? print("EDENWHY DiffLineRow \(index) \(number)") : ()
        #endif
        let line = PhoneChanges.Line(index: index, kind: kind, text: text, number: number)
        Button { if SwipeGuard.allowsTap() { model.commenting = LineTarget(path: path, line: line) } } label: {
            NumberedLine(line: line, commented: commented, width: width)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Comment on this line")
    }
}

/// Undo and Keep under a change not kept yet ("Tap a line to comment" beside them on the first).
struct DiffActionsRow: View {
    let model: ChangesModel
    var hunk: String
    var n: Int
    @Environment(\.dynamicTypeSize) private var typeSize
    var hint: Bool

    var body: some View {
        let _ = BodyCount.tick("DiffRowView")
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        let _ = FilePage.explain ? print("EDENWHY DiffActionsRow \(hunk)") : ()
        #endif
        let big = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 4) {
            if hint && big {
                Text("Tap a line to comment").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                    .padding(.leading, 4)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 8) {
                if hint && !big {
                    Text("Tap a line to comment").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                        .padding(.leading, 4)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                Button { if SwipeGuard.allowsTap() { Task { await model.undo(hunk) } } } label: {
                    Text("Undo").font(.eden(size: 15)).foregroundStyle(EdenTheme.ink)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 34)
                        .background(EdenTheme.fill, in: .capsule)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityHint("Puts change \(n) back as it was")
                .accessibilityIdentifier("undo-\(hunk)")
                Button { if SwipeGuard.allowsTap() { Task { await model.keep(hunk, kept: false) } } } label: {
                    Text("Keep").font(.eden(size: 15, weight: .semibold)).foregroundStyle(EdenTheme.accent)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 34)
                        .background(EdenTheme.accentFill.opacity(0.14), in: .capsule)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityHint("Marks change \(n) reviewed")
                .accessibilityIdentifier("keep-\(hunk)")
            }
        }
        .buttonStyle(PressScale(scale: 0.96))
        .disabled(model.busy)
        .padding(.top, 4)
        .padding(.horizontal, 10)
        .padding(.bottom, 5)
    }
}

/// "Kept" under a change kept (a tap un-keeps it).
struct DiffKeptRow: View {
    let model: ChangesModel
    var hunk: String

    var body: some View {
        let _ = BodyCount.tick("DiffRowView")
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        let _ = FilePage.explain ? print("EDENWHY DiffKeptRow \(hunk)") : ()
        #endif
        Button { if SwipeGuard.allowsTap() { Task { await model.keep(hunk, kept: true) } } } label: {
            HStack(spacing: 7) {
                Image(systemName: "checkmark").font(.eden(size: 12, weight: .semibold))
                Text("Kept").font(.eden(size: 13))
            }
            .foregroundStyle(EdenTheme.checkGreen)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.busy)
        // (on the button itself: a wrapping element made two buttons of it, 2026-11-11)
        .accessibilityLabel("Kept")
        .accessibilityHint("Tap to un-keep")
        .accessibilityIdentifier("kept-\(hunk)")
    }
}

/// The unchanged lines between two changes, folded; a tap opens them.
struct DiffFoldRow: View {
    let model: ChangesModel
    var path: String
    var start: Int
    var count: Int

    var body: some View {
        let _ = BodyCount.tick("DiffRowView")
        #if DEBUG
        let _ = FilePage.explain ? Self._printChanges() : ()
        #endif
        let opening = model.isOpening(path: path, start: start)
        let words = "\(count) line\(count == 1 ? "" : "s") that didn’t change"
        Button { if SwipeGuard.allowsTap() && !opening { Task { await model.open(path: path, start: start, count: count) } } } label: {
            HStack(spacing: 7) {
                if opening {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "chevron.down").font(.eden(size: 11, weight: .semibold))
                }
                Text(words).font(.eden(size: 12))
            }
            .foregroundStyle(EdenTheme.muted)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(EdenTheme.ink.opacity(0.03))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words)
        .accessibilityHint(opening ? "Opening" : "Shows them")
    }
}

/// A half-point line in the ink's 10 %.
struct Hairline: View {
    var body: some View {
        Rectangle().fill(EdenTheme.ink.opacity(0.10)).frame(height: 0.5).accessibilityHidden(true)
    }
}

/// One line: its number in the file (the new file's for kept and added lines, the old one's
/// for a removed line), its sign, its text; a long line wraps under its own indent. A line
/// with a comment has the accent's bar at its left.
struct NumberedLine: View {
    var line: PhoneChanges.Line
    var commented: Bool
    var width: CGFloat

    var body: some View {
        let (indent, text) = Self.indent(line.text)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(String(line.number))
                .font(.eden(size: 11.5, design: .monospaced))
                .foregroundStyle(numberInk)
                .lineLimit(1)
                .frame(width: max(0, width - DiffMetrics.scaled(5)), alignment: .trailing)
                .padding(.trailing, DiffMetrics.scaled(5))
            Text(sign)
                .font(.eden(size: 11.5, design: .monospaced))
                .foregroundStyle(ink)
                .frame(width: DiffMetrics.scaled(15))
            Text(text)
                .font(.eden(size: 11.5, design: .monospaced))
                .tracking(0.3)
                .foregroundStyle(ink)
                .padding(.leading, CGFloat(indent) * DiffMetrics.charWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
        .padding(.trailing, 10)
        .background(background)
        .overlay(alignment: .leading) {
            if commented { Rectangle().fill(EdenTheme.accentFill).frame(width: 3) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        // (its words without the indent: VoiceOver reads code, not the spaces before it)
        .accessibilityLabel("\(line.kind == .added ? "Added" : line.kind == .removed ? "Removed" : "Line") \(String(line.number)): \(text)")
    }

    /// A line's leading spaces (a tab counts 4) and the rest.
    static func indent(_ text: String) -> (Int, String) {
        var count = 0
        var rest = Substring(text)
        while let first = rest.first, first == " " || first == "\t" {
            count += first == "\t" ? 4 : 1
            rest = rest.dropFirst()
        }
        return (count, String(rest))
    }

    private var sign: String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        case .context: ""
        }
    }

    private var ink: Color {
        switch line.kind {
        case .added: EdenTheme.addedInk
        case .removed: EdenTheme.removedInk
        case .context: EdenTheme.ink2
        }
    }

    /// A changed line's number: its code's ink, a little lighter, still 4.5:1 on the line's
    /// ground (ContrastTests; at 0.55 it was 2.6:1).
    static let numberOpacity = 0.85

    private var numberInk: Color {
        switch line.kind {
        case .added: EdenTheme.addedInk.opacity(Self.numberOpacity)
        case .removed: EdenTheme.removedInk.opacity(Self.numberOpacity)
        case .context: EdenTheme.muted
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

/// The owner's comment under its line: their blue bubble, and what happened to it.
struct CommentBubble: View {
    var comment: SentComment

    var body: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(comment.text)
                .font(.eden(size: 14))
                .lineSpacing(2)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(EdenTheme.accentFill.opacity(0.88))
                        .overlay {
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .fill(LinearGradient(stops: [.init(color: .white.opacity(0.25), location: 0), .init(color: .white.opacity(0), location: 0.55)],
                                                     startPoint: .top, endPoint: .bottom))
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.45), location: 0), .init(color: .clear, location: 0.14)],
                                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        }
                        .shadow(color: EdenTheme.accentFill.opacity(0.22), radius: 6, y: 4)
                }
                .frame(maxWidth: 290, alignment: .trailing)
            HStack(spacing: 4) {
                switch comment.state {
                case .sending:
                    ProgressView().controlSize(.mini)
                    Text("Sending…")
                case .sent:
                    Image(systemName: "checkmark").font(.eden(size: 10, weight: .bold)).foregroundStyle(EdenTheme.checkGreen)
                    Text("Sent to the session")
                case .failed:
                    Image(systemName: "exclamationmark.circle").foregroundStyle(EdenTheme.failInk)
                    Text("Not sent")
                }
            }
            .font(.eden(size: 12))
            .foregroundStyle(EdenTheme.muted)
            .padding(.trailing, 4)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, 8)
        .padding(.leading, 46)
        .padding(.trailing, 10)
        .padding(.bottom, 9)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Your comment: \(comment.text). \(comment.state == .sent ? "Sent to the session" : comment.state == .sending ? "Sending" : "Not sent")")
    }
}

/// The end of a file's diff while changes in it are left to review: Mark reviewed keeps them
/// all at once (a big file's forty changes in one tap), as Keep does one at a time.
struct MarkReviewedRow: View {
    /// (Held, not read from the environment: see FilePage. Read for busy only, a Keep under way.)
    let model: ChangesModel
    var path: String
    var left: Int

    var body: some View {
        let _ = BodyCount.tick("MarkReviewedRow")
        let changes = "\(left) change\(left == 1 ? "" : "s")"
        Button { if SwipeGuard.allowsTap() { Task { await model.markReviewed(path) } } } label: {
            VStack(spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.eden(size: 15, weight: .semibold)).accessibilityHidden(true)
                    Text("Mark reviewed").font(.eden(size: 15, weight: .semibold))
                }
                .foregroundStyle(EdenTheme.accent)
                Text("Keeps the \(changes) left in this file").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(EdenTheme.accentFill.opacity(0.07))
            .overlay(alignment: .top) { Hairline() }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.busy)
        .accessibilityLabel("Mark reviewed")
        .accessibilityHint("Keeps the \(changes) left in this file")
        // (its file's: the pages beside this one are made too, each with its own)
        .accessibilityIdentifier("mark-reviewed:\(path)")
    }
}

/// The swipe hint's glass: a capsule, or a rounded card when its words wrap (the largest
/// text sizes).
struct HintGlass: ViewModifier {
    var rounded: Bool

    func body(content: Content) -> some View {
        if rounded {
            content.gGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else {
            content.gGlass(Capsule())
        }
    }
}
