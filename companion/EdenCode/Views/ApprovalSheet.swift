import SwiftUI
import UniformTypeIdentifiers

/// A card that waits on the owner, inside its session (G4, GAsk.dc.html): a glass card where
/// the input bar was, with the question, why it asks, the command, Not now and Allow (Face ID
/// first for a command or an "always", as the Mac asks Touch ID), and "Reply instead" (the
/// input bar comes back; what the owner writes goes back as the card's no, with those words).
/// A Mac-only card takes only its no here. A Claude question shows its options.
struct AskCard: View {
    let card: PhoneCard
    /// "Reply instead"; nil where there's no input bar to reply in.
    var onReply: (() -> Void)?
    /// The most it may take at the largest text sizes; past that its words scroll inside it
    /// (the iPhone's, over the input box: the two didn't fit a screen, and their words overlapped).
    var most: CGFloat = .infinity
    var onAnswered: () -> Void = {}
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @State private var working = false
    @State private var problem: String?
    /// The whole command shown, not its first lines.
    @State private var wholeCommand = false

    private var standing: [ApprovalChoice] { card.yesChoices.filter(card.isStanding) }
    private var yes: ApprovalChoice? { card.yesChoices.first { !card.isStanding($0) } }

    var body: some View {
        LargeTextScroll(most: most) { content.padding(16) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .gGlass(RoundedRectangle(cornerRadius: 30, style: .continuous), white: 0.55, shadowRadius: 20, shadowY: 16, shadowOpacity: 0.2)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Eden Code asks")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(card.approval.question)
                .font(.eden(size: 17, weight: .semibold))
                .foregroundStyle(EdenTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(Self.why(card))
                .font(.eden(size: 14))
                .lineSpacing(3.5)
                .foregroundStyle(EdenTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !card.approval.detail.isEmpty {
                commandBox
            }
            if let problem {
                Text(problem).font(.eden(size: 13)).foregroundStyle(EdenTheme.failInk)
            }
            if (card.approval.isQuestion || card.isPlan) && !card.macOnly {
                options
            } else {
                buttons
            }
            links
        }
    }

    /// The command: its first lines, and all of it on a tap (scrolling inside its own box past
    /// a screenful), so nothing the owner allows went unseen (a 20-line heredoc, on the iPad).
    @ViewBuilder private var commandBox: some View {
        let cut = Self.commandIsCut(card.approval.detail)
        VStack(alignment: .leading, spacing: 8) {
            if wholeCommand {
                ScrollView(.vertical) {
                    command.frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: Self.wholeCommandHeight)
            } else {
                command.lineLimit(Self.commandLines)
            }
            if cut {
                Button { wholeCommand.toggle() } label: {
                    Text(wholeCommand ? "Show less" : "Show the whole command")
                        .font(.eden(size: 13, weight: .semibold))
                        .foregroundStyle(EdenTheme.accent)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ask-whole-command")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gGlass(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .textSelection(.enabled)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Command: \(card.approval.detail)")
    }

    /// The command's lines shown before a tap shows the rest.
    static let commandLines = 6
    /// The whole command's box at most; past that it scrolls inside it.
    static let wholeCommandHeight: CGFloat = 360

    /// Whether the command may be longer than its first `commandLines` lines show: more lines
    /// than that, or lines long enough to wrap past them (counted at a narrow card's width, so
    /// the button shows whenever anything could be cut).
    static func commandIsCut(_ detail: String, perLine: Int = 36) -> Bool {
        let lines = detail.split(separator: "\n", omittingEmptySubsequences: false)
        var shown = 0
        for line in lines {
            shown += max(1, (line.count + perLine - 1) / perLine)
            if shown > commandLines { return true }
        }
        return false
    }

    private var command: some View {
        Text(card.approval.detail.hasPrefix("$ ") ? String(card.approval.detail.dropFirst(2)) : card.approval.detail)
            .font(.eden(size: 12, design: .monospaced))
            // SF Mono sets a touch wider than the mockup's; a hair of tracking keeps a usual
            // command on one line, as drawn.
            .tracking(-0.25)
            .foregroundStyle(EdenTheme.ink2)
    }

    /// Why it asks, in a line.
    static func why(_ card: PhoneCard) -> String {
        if card.macOnly { return "This one needs Touch ID on your Mac. You can say no here; to allow it, answer on your Mac." }
        if card.approval.isQuestion { return "Pick one, or reply in your own words." }
        if card.isPlan { return "Pick how it goes on, or say what to change." }
        if card.faceID { return "It runs this on your Mac. Face ID makes sure it’s you first." }
        return "The session waits for your answer."
    }

    /// The no's words: "Not now" for an approval's plain deny, the Mac's own otherwise (a
    /// question's "Skip").
    static func noLabel(_ card: PhoneCard) -> String {
        let no = card.noChoice
        if card.approval.isQuestion || card.isPlan { return no.label }
        return ["deny", "no", "reject"].contains(no.id.lowercased()) || ["deny", "no"].contains(no.label.lowercased()) ? "Not now" : no.label
    }

    private var buttons: some View {
        TwoButtons(ratio: 1.3, spacing: 8) {
            Button { answer(card.noChoice) } label: {
                Text(Self.noLabel(card))
                    .font(.eden(size: 16, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(EdenTheme.fill, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(PressScale(scale: 0.97))
        } second: {
            if card.macOnly {
                Label("Answer on your Mac", systemImage: "desktopcomputer")
                    .font(.eden(size: 14, weight: .semibold)).foregroundStyle(EdenTheme.muted)
                    .frame(maxWidth: .infinity, minHeight: 50)
            } else if let yes {
                Button { answer(yes) } label: {
                    HStack(spacing: 7) {
                        if card.needsFaceID(yes) { Image(systemName: "faceid").font(.eden(size: 16, weight: .medium)) }
                        Text(yes.label).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .font(.eden(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(EdenTheme.accentFill, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(PressScale(scale: 0.97))
                .accessibilityLabel(card.needsFaceID(yes) ? "\(yes.label), with Face ID" : yes.label)
            }
        }
        .disabled(working)
    }

    private var options: some View {
        VStack(spacing: 8) {
            ForEach(card.yesChoices) { choice in
                Button { answer(choice) } label: {
                    Text(choice.label)
                        .font(.eden(size: 16, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(EdenTheme.fill, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(PressScale(scale: 0.97))
            }
        }
        .disabled(working)
    }

    /// "Reply instead"; a question's skip; the always-allow answers.
    @ViewBuilder private var links: some View {
        let skip = (card.approval.isQuestion || card.isPlan) && !card.macOnly
        if onReply != nil || skip || (!standing.isEmpty && !card.macOnly) {
            HStack(spacing: 22) {
                if skip {
                    Button { answer(card.noChoice) } label: { link(Self.noLabel(card)) }
                }
                if let onReply {
                    Button { if SwipeGuard.allowsTap() { onReply() } } label: { link("Reply instead") }
                }
                if !standing.isEmpty && !card.macOnly {
                    Menu {
                        ForEach(standing) { choice in
                            Button(choice.label) { answer(choice) }
                        }
                    } label: {
                        link("Always…")
                    }
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .padding(.vertical, -8)
            .disabled(working)
        }
    }

    /// A link's words in a 44 pt target (they were their words' height, about 20 pt).
    private func link(_ words: String) -> some View {
        Text(words)
            .font(.eden(size: 15))
            .foregroundStyle(working ? EdenTheme.muted : EdenTheme.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
    }

    private func answer(_ choice: ApprovalChoice) {
        // A swipe that started on Allow (to open the drawer) is no answer.
        guard SwipeGuard.allowsTap() else { return }
        working = true
        problem = nil
        Task {
            let ok = await store.answer(card, choice)
            working = false
            if ok {
                onAnswered()
                if store.sheetCard?.id == card.id { store.sheetCard = nil }
            } else if !card.needsFaceID(choice) {
                problem = "Your Mac didn’t take that answer. The card may have gone."
            } else {
                // (No passcode, nothing to check the owner with: refused, and said why. R2-62)
                problem = OwnerCheck.passcodeNote(OwnerCheck.lock(), device: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")
            }
        }
    }
}

/// The iPhone's small card above the input box (the redesign's 4 A, the owner's pick,
/// 2026-11-11; approval.css .ask-mini): what the step wants in one line with its icon ("Run a
/// database migration", the step's own words when the Mac sends them), the command in small
/// mono under it (a tap shows all of it), Deny and Allow (Face ID first) as big buttons, and
/// the Mac's other yes as a small link ("Always for this command", after Face ID, which says
/// its scope). The input box stays under it: what's typed there goes back as the no, with the
/// words (SessionScreen.submit). 153 pt at the default text size; it grows with the text.
struct CompactAskCard: View {
    let card: PhoneCard
    /// The most its line and command may take at the largest text sizes; past that they scroll
    /// and Deny, Allow and the link stay in sight (with the input box under it, all of it at
    /// once didn't fit a screen: the link's words ran over the buttons and the box).
    var topMost: CGFloat = .infinity
    var onAnswered: () -> Void = {}
    @Environment(EdenCodeStore.self) private var store
    @State private var working = false
    @State private var problem: String?
    /// The whole command (a tap on the card's top), not its first line.
    @State private var whole = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The icon's column and the command's indent under the line (17 and 25 pt), grown with the text.
    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 25

    var body: some View {
        let _ = BodyCount.tick("CompactAskCard")
        VStack(alignment: .leading, spacing: 0) {
            LargeTextScroll(most: topMost) { top }
            if let problem {
                Text(problem)
                    .font(.eden(size: 13))
                    .foregroundStyle(EdenTheme.failInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            buttons.padding(.top, 12)
            if let other = card.linkChoice {
                link(other)
            } else {
                Color.clear.frame(height: 14)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gGlass(RoundedRectangle(cornerRadius: 24, style: .continuous), white: 0.55, shadowRadius: 14, shadowY: 10, shadowOpacity: 0.16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Eden Code asks")
        .accessibilityIdentifier("approval-card")
    }

    /// The icon, the one line and the command; a tap shows the whole command, or its first line again.
    private var top: some View {
        Button { whole.toggle() } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: Self.symbol(card))
                        .font(.eden(size: 15, weight: .semibold))
                        .foregroundStyle(GStatus.ink(.needsYou))
                        .frame(width: iconWidth)
                    Text(card.line)
                        .font(.eden(size: 16, weight: .semibold))
                        .foregroundStyle(EdenTheme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !card.command.isEmpty {
                    Text(card.command)
                        .font(.eden(size: 12, design: .monospaced))
                        // (SF Mono sets a touch wider than the mockup's: a usual command stays on one line.)
                        .tracking(-0.25)
                        .foregroundStyle(EdenTheme.muted)
                        // (All of it at the largest text sizes, where one line holds a few words.)
                        .lineLimit(whole || typeSize.isAccessibilitySize ? 14 : 1)
                        .truncationMode(.middle)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, indent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // (A 44 pt target at least, without moving the card's lines.)
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -4)
        .accessibilityElement(children: .ignore)
        // (Its own words replace the button's, and with them went "button" for VoiceOver.)
        .accessibilityAddTraits(card.command.isEmpty ? [] : .isButton)
        .accessibilityLabel(card.command.isEmpty ? card.line : "\(card.line). Command: \(card.command)")
        .accessibilityHint(card.command.isEmpty ? "" : whole ? "Shows the command's first line" : "Shows the whole command")
        .contextMenu {
            if !card.command.isEmpty {
                Button { PrivateClipboard.copy(card.command) } label: { Label("Copy the command", systemImage: "doc.on.doc") }
            }
        }
    }

    private var buttons: some View {
        TwoButtons(ratio: 1.3, spacing: 8, least: 46) {
            Button { answer(card.noChoice) } label: {
                Text("Deny")
                    .font(.eden(size: 16, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                    // (As tall as the row: Allow's Face ID glyph can make it the taller.)
                    .frame(maxWidth: .infinity, minHeight: 46, maxHeight: .infinity)
                    .background(EdenTheme.fill, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(PressScale(scale: 0.97))
            .accessibilityLabel("Deny")
        } second: {
            if let allow = card.allowChoice {
                let faceID = card.needsFaceID(allow)
                Button { answer(allow) } label: {
                    HStack(spacing: 7) {
                        if faceID { Image(systemName: "faceid").font(.eden(size: 17, weight: .medium)) }
                        Text("Allow").lineLimit(1)
                    }
                    .font(.eden(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46, maxHeight: .infinity)
                    .background(EdenTheme.accentFill, in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(PressScale(scale: 0.97))
                .accessibilityLabel(faceID ? "Allow, with Face ID" : "Allow")
            }
        }
        .disabled(working)
    }

    /// The small link (44 pt tall: 14 above and below its line, as approval.css has it).
    private func link(_ choice: ApprovalChoice) -> some View {
        let standing = card.isStanding(choice)
        return Button { answer(choice, reason: standing ? card.standingReason(choice) : nil) } label: {
            Text(card.linkWords(choice))
                .font(.eden(size: 13))
                .foregroundStyle(working ? EdenTheme.muted : EdenTheme.accent)
                .multilineTextAlignment(.center)
                // (Two lines at the largest text sizes, not "Always for this com…".)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .disabled(working)
        .accessibilityLabel(card.linkWords(choice))
        .accessibilityHint(standing ? "\(card.standingReason(choice)). Face ID first" : "")
    }

    /// The step's icon: a command, an edit, a page, a read outside the project, the copy.
    static func symbol(_ card: PhoneCard) -> String {
        if card.copy != nil { return "arrow.triangle.branch" }
        switch card.tool {
        case "Bash": return "apple.terminal"
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "pencil"
        case "WebFetch", "WebSearch": return "globe"
        case "Read", "Glob", "Grep": return "doc.text.magnifyingglass"
        default:
            let tool = card.tool.lowercased()
            if tool.contains("browser") { return "safari" }
            if tool.contains("simulator") { return "iphone" }
            return "hand.raised"
        }
    }

    private func answer(_ choice: ApprovalChoice, reason: String? = nil) {
        // A swipe that started on Allow (to open the drawer) is no answer.
        guard SwipeGuard.allowsTap() else { return }
        working = true
        problem = nil
        Task {
            let ok = await store.answer(card, choice, reason: reason)
            working = false
            if ok {
                onAnswered()
                if store.sheetCard?.id == card.id { store.sheetCard = nil }
            } else if !card.needsFaceID(choice) {
                problem = "Your Mac didn’t take that answer. The card may have gone."
            } else {
                // (No passcode, nothing to check the owner with: refused, and said why. R2-62)
                problem = OwnerCheck.passcodeNote(OwnerCheck.lock(), device: UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")
            }
        }
    }
}

/// Two buttons side by side, the second `ratio` times as wide (the mockups' 1 : 1.4), as tall
/// as the taller needs: at least 50 pt, more at the largest text sizes (a fixed 50 pt cut
/// their words short: "Not n…", "Open pull…").
struct TwoButtons<First: View, Second: View>: View {
    var ratio: CGFloat
    var spacing: CGFloat = 10
    var least: CGFloat = 50
    @ViewBuilder var first: First
    @ViewBuilder var second: Second

    var body: some View {
        RatioRow(ratio: ratio, spacing: spacing, least: least) {
            first
            second
        }
    }
}

/// Its content as it is, but at the largest text sizes (AX1 to AX3) no taller than `most`: past
/// that it scrolls, at its own height below it (FitOrScroll).
struct LargeTextScroll<Content: View>: View {
    var most: CGFloat
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize && most.isFinite {
            FitOrScroll(most: most) { content }
        } else {
            content
        }
    }
}

/// Its content at its own height up to `most`; past that, a scroll view `most` tall (its
/// indicator flashes, so it shows there's more). Measured once laid out: until then it takes
/// up to `most`.
struct FitOrScroll<Content: View>: View {
    var most: CGFloat
    @ViewBuilder var content: Content
    @State private var height: CGFloat?

    var body: some View {
        ScrollView(.vertical) {
            content
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicatorsFlash(onAppear: true)
        // (Its own height up to `most`, but less when the screen hasn't that much room: at AX5,
        // past the old AX3 stop, the card, the box and the header together are taller than an
        // iPhone, and the card's link then ran over Deny and Allow. The words scroll instead.)
        .frame(minHeight: min(height ?? most, 44), idealHeight: height.map { min($0, most) } ?? most,
               maxHeight: height.map { min($0, most) } ?? most)
        .layoutPriority(-1)
    }
}

/// Lays out two views side by side, the second `ratio` times as wide as the first, both as
/// tall as the taller one wants (never less than `least`).
struct RatioRow: Layout {
    var ratio: CGFloat
    var spacing: CGFloat
    var least: CGFloat

    func widths(_ total: CGFloat) -> (CGFloat, CGFloat) {
        let room = max(0, total - spacing)
        return (room / (1 + ratio), room * ratio / (1 + ratio))
    }

    private func height(_ subviews: Subviews, _ width: CGFloat) -> CGFloat {
        let (a, b) = widths(width)
        let heights: [CGFloat] = zip(subviews, [a, b]).map { view, width in view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let tallest: CGFloat = heights.max() ?? 0
        return max(least, tallest)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: height(subviews, width))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (a, b) = widths(bounds.width)
        for (index, view) in subviews.prefix(2).enumerated() {
            let x = index == 0 ? bounds.minX : bounds.minX + a + spacing
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                       proposal: ProposedViewSize(width: index == 0 ? a : b, height: bounds.height))
        }
    }
}

/// A card with no session to show it in (G4's card on its own): a dimmed backdrop (a tap
/// closes it) and the card rising from the bottom.
struct ApprovalOverlay: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        ZStack(alignment: .bottom) {
            if let card = store.sheetCard {
                Color.black.opacity(0.35).ignoresSafeArea()
                    .onTapGesture { store.sheetCard = nil }
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                    .transition(.opacity)
                AskCard(card: card)
                    .id(card.id)
                    .padding(.horizontal, 12)
                    .padding(.bottom, -4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .simultaneousGesture(DragGesture().onEnded { if $0.translation.height > 80 { store.sheetCard = nil } })
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: store.sheetCard?.id)
        .onChange(of: store.sheetCard?.id) { _, id in
            // (the composer's keyboard goes down: the card's buttons are where it was)
            if id != nil { Keyboard.dismiss() }
        }
    }
}

/// A command (which can carry a token) copied for this iPhone only, and not for long: not to
/// the owner's other devices through Universal Clipboard, gone from the pasteboard after a
/// couple of minutes.
enum PrivateClipboard {
    static let lasts: TimeInterval = 120

    static func options(now: Date = Date()) -> [UIPasteboard.OptionsKey: Any] {
        [.localOnly: true, .expirationDate: now.addingTimeInterval(lasts)]
    }

    static func copy(_ text: String, to pasteboard: UIPasteboard = .general) {
        pasteboard.setItems([[UTType.utf8PlainText.identifier: text]], options: options())
    }
}
