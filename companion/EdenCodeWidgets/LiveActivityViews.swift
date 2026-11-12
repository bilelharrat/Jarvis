import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// An Eden Code session's Live Activity, as the iPhone redesign's 7 B draws it (2026-11-11,
// docs/design/2026-11-11-iphone-redesign: 07-live-activity-b-1 and b-2, la.css): on the Lock
// Screen the ask with its command, Deny and Allow; the working card with the step, a bar, the
// time, the model and cost so far and Stop; and the receipt it ends with. In the Dynamic
// Island the mark and the time (compact), a ring (minimal), and opened, the step with Stop or
// the ask with Deny and Allow. Sizes are the mockup's points.

// MARK: - Colours (the kit's tokens)

enum LiveInk {
    static func ink(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(white: 0.961) : Color(red: 0x1D / 255, green: 0x1D / 255, blue: 0x1F / 255) }
    static func ink2(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(red: 0xD1 / 255, green: 0xD1 / 255, blue: 0xD6 / 255) : Color(red: 0x3A / 255, green: 0x3A / 255, blue: 0x3C / 255) }
    static func muted(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(red: 0xAE / 255, green: 0xAE / 255, blue: 0xB2 / 255) : Color(red: 0x6E / 255, green: 0x6E / 255, blue: 0x73 / 255) }
    static func accent(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(red: 0x0A / 255, green: 0x84 / 255, blue: 1) : Color(red: 0, green: 0x7A / 255, blue: 1) }
    static func needs(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(red: 1, green: 0xB3 / 255, blue: 0x40 / 255) : Color(red: 0xC9 / 255, green: 0x34 / 255, blue: 0) }
    static func orange(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255) : Color(red: 1, green: 0x95 / 255, blue: 0) }
    static func fill(_ scheme: ColorScheme) -> Color { Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(scheme == .dark ? 0.24 : 0.14) }
    static func codeBox(_ scheme: ColorScheme) -> Color { Color.white.opacity(scheme == .dark ? 0.07 : 0.55) }
    static func codeEdge(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07) }
    static func red(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(red: 1, green: 0x45 / 255, blue: 0x3A / 255) : Color(red: 1, green: 0x3B / 255, blue: 0x30 / 255) }

    // The island is always black.
    static let islandBlue = Color(red: 0x3B / 255, green: 0x9B / 255, blue: 1)
    static let islandAllow = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 1)
    static let islandOrange = Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255)
    static let islandNeeds = Color(red: 1, green: 0xB3 / 255, blue: 0x40 / 255)
    static let islandSoft = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255)
    static let islandButton = Color.white.opacity(0.16)
}

// MARK: - Type

/// The mockup's point sizes, scaled with the reader's text size, within what a Live Activity
/// (160 pt at most) can hold: from 0.9 to 1.15 of the mockup. Longer lines end in "…".
struct LiveFont {
    let scale: CGFloat

    init(_ size: DynamicTypeSize) {
        let body = UIFontMetrics(forTextStyle: .body).scaledValue(for: 17, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
        scale = min(1.15, max(0.9, body / 17))
    }

    func callAsFunction(_ base: CGFloat, _ weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        .system(size: (base * scale).rounded(), weight: weight, design: mono ? .monospaced : .default)
    }
}

// MARK: - The mark

/// Eden's mark: two interlocking chevrons (DESIGN.md; the kit's ic-eden, stroked 30 in its
/// 442 × 454 box, round joins).
struct EdenMark: Shape {
    func path(in rect: CGRect) -> Path {
        let box = CGRect(x: 27, y: 65, width: 442, height: 454)
        let scale = min(rect.width / box.width, rect.height / box.height)
        let dx = rect.minX + (rect.width - box.width * scale) / 2
        let dy = rect.minY + (rect.height - box.height * scale) / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: dx + (x - box.minX) * scale, y: dy + (y - box.minY) * scale) }
        var path = Path()
        for shape in [[(211, 93), (314, 90), (444, 236), (343, 353), (249, 352), (333, 251)],
                      [(252, 235), (160, 346), (282, 491), (186, 494), (52, 350), (151, 234)]] {
            path.move(to: p(CGFloat(shape[0].0), CGFloat(shape[0].1)))
            for point in shape.dropFirst() { path.addLine(to: p(CGFloat(point.0), CGFloat(point.1))) }
            path.closeSubpath()
        }
        return path.strokedPath(StrokeStyle(lineWidth: 30 * scale, lineJoin: .round))
    }
}

/// Eden Code's app icon, small: a cream tile, the navy mark, a coral cursor dash.
struct EdenCodeTile: View {
    var size: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0xFB / 255, green: 0xF7 / 255, blue: 0xEE / 255),
                                              Color(red: 0xF1 / 255, green: 0xE9 / 255, blue: 0xD8 / 255)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5))
            EdenMark()
                .fill(Color(red: 0x0E / 255, green: 0x27 / 255, blue: 0x47 / 255))
                .frame(width: size * 0.6, height: size * 0.6)
                .offset(x: size * 0.2, y: size * 0.2)
            RoundedRectangle(cornerRadius: 1)
                .fill(Color(red: 0xD9 / 255, green: 0x60 / 255, blue: 0x4F / 255))
                .frame(width: size * 0.16, height: max(1, size * 0.05))
                .offset(x: size * 0.62, y: size * 0.66)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Pieces

/// Deny and Allow side by side, 1 : 1.3 (the mockup's grid).
struct WeightedPair: Layout {
    var spacing: CGFloat = 8
    var weights: (CGFloat, CGFloat) = (1, 1.3)

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 300, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else {
            for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
            return
        }
        let room = max(0, bounds.width - spacing)
        let first = room * weights.0 / (weights.0 + weights.1)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: first, height: bounds.height))
        subviews[1].place(at: CGPoint(x: bounds.minX + first + spacing, y: bounds.minY),
                          proposal: ProposedViewSize(width: room - first, height: bounds.height))
    }
}

/// The thin bar under the step: how many of its to-dos are done.
struct LiveBar: View {
    var value: Double
    var track: Color
    var tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(tint).frame(width: max(5, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 5)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((min(1, max(0, value)) * 100).rounded())) percent")
    }
}

/// The face-ID glyph on Allow.
private let faceID = "faceid"

// MARK: - The Lock Screen

struct LockScreenLiveView: View {
    var card: LiveCard
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var type: LiveFont { LiveFont(typeSize) }

    var body: some View {
        Group {
            switch card.phase {
            case .asking: asking
            case .working: working
            case .done: done
            }
        }
        .activityBackgroundTint(nil)
        .activitySystemActionForegroundColor(LiveInk.ink(scheme))
    }

    private func header<Trailing: View>(@ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 8) {
            EdenCodeTile(size: 22)
            Text(card.title)
                .font(type(16, .semibold))
                .foregroundStyle(LiveInk.ink(scheme))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .frame(minHeight: 22)
    }

    // The ask: its line, the exact command, Deny and Allow (158 pt, under iOS's 160).
    private var asking: some View {
        VStack(alignment: .leading, spacing: 0) {
            header {
                HStack(spacing: 5) {
                    Circle().fill(LiveInk.orange(scheme)).frame(width: 7, height: 7)
                    Text("Needs your OK")
                        .font(type(13, .semibold))
                        .foregroundStyle(LiveInk.needs(scheme))
                        .lineLimit(1)
                }
                .fixedSize()
            }
            Text(card.question)
                .font(type(15))
                .foregroundStyle(LiveInk.ink(scheme))
                .lineLimit(1)
                .padding(.top, 5)
            if !card.command.isEmpty {
                Text(card.command)
                    .font(type(12.5, mono: true))
                    .foregroundStyle(LiveInk.ink2(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LiveInk.codeBox(scheme), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(LiveInk.codeEdge(scheme), lineWidth: 0.5))
                    .padding(.top, 8)
                    .accessibilityLabel("Command: \(card.command)")
            }
            WeightedPair {
                denyButton
                allowButton
            }
            .padding(.top, 10)
        }
        .padding(.top, 12)
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var denyButton: some View {
        if let id = card.askID, let deny = card.deny, let session = card.session {
            Button(intent: DenyAskIntent(card: id, choice: deny, session: session)) {
                Text("Deny").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LiveFillButton(fill: LiveInk.fill(scheme), ink: LiveInk.ink(scheme), height: 44, size: 16))
            .accessibilityLabel("Deny")
        } else {
            Link(destination: card.url) {
                Text("Open").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LiveFillButton(fill: LiveInk.fill(scheme), ink: LiveInk.ink(scheme), height: 44, size: 16))
            .accessibilityLabel("Open the session")
        }
    }

    @ViewBuilder private var allowButton: some View {
        if let id = card.askID, let allow = card.allow, let session = card.session {
            Button(intent: AllowAskIntent(card: id, choice: allow, session: session)) {
                Label("Allow", systemImage: faceID).labelStyle(LiveIconLabel(gap: 7, iconSize: 19))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LiveFillButton(fill: LiveInk.accent(scheme), ink: .white, height: 44, size: 16))
            .accessibilityLabel("Allow")
            .accessibilityHint("Asks for Face ID or your passcode first.")
        } else {
            // Not answerable here: the full ask opens in the app (where Allow asks Face ID).
            Link(destination: card.url) {
                Label("Answer", systemImage: "arrow.up.forward.app").labelStyle(LiveIconLabel(gap: 7, iconSize: 17))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LiveFillButton(fill: LiveInk.accent(scheme), ink: .white, height: 44, size: 16))
            .accessibilityLabel("Answer in Eden Code")
        }
    }

    // Working: the step, the bar, what it has cost so far, Stop.
    private var working: some View {
        VStack(alignment: .leading, spacing: 0) {
            header {
                if let start = card.startedAt {
                    Text(start, style: .timer)
                        .font(type(16, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(LiveInk.accent(scheme))
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 70, alignment: .trailing)
                }
            }
            Text(card.step)
                .font(type(14))
                .foregroundStyle(LiveInk.muted(scheme))
                .lineLimit(1)
                .padding(.top, 4)
            if let progress = card.progress {
                LiveBar(value: progress, track: LiveInk.accent(scheme).opacity(0.2), tint: LiveInk.accent(scheme))
                    .padding(.top, 10)
            }
            HStack(spacing: 10) {
                Text(card.spent)
                    .font(type(13))
                    .foregroundStyle(LiveInk.muted(scheme))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let session = card.session {
                    Button(intent: StopSessionIntent(session: session)) {
                        Label("Stop", systemImage: "stop.fill").labelStyle(LiveIconLabel(gap: 7, iconSize: 12))
                            .padding(.leading, 13)
                            .padding(.trailing, 16)
                    }
                    .buttonStyle(LiveFillButton(fill: LiveInk.fill(scheme), ink: LiveInk.ink(scheme), height: 40, size: 15))
                    .accessibilityLabel("Stop \(card.title)")
                }
            }
            .padding(.top, 7)
        }
        .padding(.top, 12)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    // Done: the receipt, as the Done notification says it, with how long ago it ended.
    private var done: some View {
        HStack(alignment: .center, spacing: 11) {
            EdenCodeTile(size: 38)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(card.doneTitle)
                        .font(type(15, .semibold))
                        .foregroundStyle(card.failed ? LiveInk.red(scheme) : LiveInk.ink(scheme))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let finished = card.finishedAt {
                        // "25 min ago", kept current by the system.
                        Text(.currentDate, format: .reference(to: finished, allowedFields: [.day, .hour, .minute], maxFieldCount: 1))
                            .font(type(13))
                            .foregroundStyle(LiveInk.muted(scheme))
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                ForEach(Array(card.doneLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(type(15))
                        .foregroundStyle(LiveInk.ink(scheme))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 12)
        .padding(.leading, 13)
        .padding(.trailing, 14)
        .padding(.bottom, 13)
    }
}

/// A filled capsule button (Deny, Allow, Stop) with the mockup's height and type, and a touch
/// area of `hit` points (44 where the card has the room; the island's ask keeps its 40 within
/// iOS's 160 pt).
struct LiveFillButton: ButtonStyle {
    var fill: Color
    var ink: Color
    var height: CGFloat
    var size: CGFloat
    var hit: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, style: self)
    }

    private struct Face: View {
        let configuration: Configuration
        let style: LiveFillButton
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            configuration.label
                .font(LiveFont(typeSize)(style.size, .semibold))
                .foregroundStyle(style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(height: style.height)
                .background(style.fill, in: Capsule())
                .opacity(configuration.isPressed ? 0.7 : 1)
                .padding(.vertical, max(0, style.hit - style.height) / 2)
                .contentShape(Rectangle())
        }
    }
}

/// An icon before its words, at a given gap and glyph size.
struct LiveIconLabel: LabelStyle {
    var gap: CGFloat
    var iconSize: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: gap) {
            configuration.icon.font(.system(size: iconSize, weight: .medium))
            configuration.title
        }
    }
}

// MARK: - The Dynamic Island

/// The mark, at a size, in the island's blue (orange while it asks).
struct IslandMark: View {
    var size: CGFloat
    var asking: Bool

    var body: some View {
        EdenMark()
            .fill(asking ? LiveInk.islandOrange : LiveInk.islandBlue)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct IslandTrailing: View {
    var card: LiveCard
    @Environment(\.dynamicTypeSize) private var typeSize
    private var type: LiveFont { LiveFont(typeSize) }

    var body: some View {
        switch card.phase {
        case .asking:
            Text("Needs your OK")
                .font(type(14, .semibold))
                .foregroundStyle(LiveInk.islandNeeds)
                .lineLimit(1)
                .fixedSize()
        case .working:
            if let start = card.startedAt {
                Text(start, style: .timer)
                    .font(type(17, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(LiveInk.islandBlue)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 80, alignment: .trailing)
            }
        case .done:
            Image(systemName: card.failed ? "xmark.circle.fill" : "checkmark.circle.fill")
                .font(type(17, .semibold))
                .foregroundStyle(card.failed ? Color.red : Color.green)
                .accessibilityLabel(card.failed ? "Failed" : "Done")
        }
    }
}

struct IslandBottom: View {
    var card: LiveCard
    @Environment(\.dynamicTypeSize) private var typeSize
    private var type: LiveFont { LiveFont(typeSize) }

    var body: some View {
        switch card.phase {
        case .asking:
            // (Tight: iOS caps the opened island's height, and with 44 pt targets the buttons'
            // lower half was cut off at the island's bottom.)
            VStack(alignment: .leading, spacing: 0) {
                Text(card.title)
                    .font(type(12))
                    .foregroundStyle(LiveInk.islandSoft.opacity(0.6))
                    .lineLimit(1)
                Text(card.question)
                    .font(type(16, .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !card.command.isEmpty {
                    Text(card.command)
                        .font(type(12.5, mono: true))
                        .foregroundStyle(LiveInk.islandSoft.opacity(0.72))
                        .lineLimit(1)
                        .padding(.top, 1)
                        .accessibilityLabel("Command: \(card.command)")
                }
                WeightedPair {
                    if let id = card.askID, let deny = card.deny, let session = card.session {
                        Button(intent: DenyAskIntent(card: id, choice: deny, session: session)) {
                            Text("Deny").frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(LiveFillButton(fill: LiveInk.islandButton, ink: .white, height: 40, size: 15))
                        .accessibilityLabel("Deny")
                    } else {
                        Link(destination: card.url) { Text("Open").frame(maxWidth: .infinity, minHeight: 40) }
                            .buttonStyle(LiveFillButton(fill: LiveInk.islandButton, ink: .white, height: 40, size: 15))
                            .accessibilityLabel("Open the session")
                    }
                    if let id = card.askID, let allow = card.allow, let session = card.session {
                        Button(intent: AllowAskIntent(card: id, choice: allow, session: session)) {
                            Label("Allow", systemImage: faceID).labelStyle(LiveIconLabel(gap: 7, iconSize: 17))
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(LiveFillButton(fill: LiveInk.islandAllow, ink: .white, height: 40, size: 15))
                        .accessibilityLabel("Allow")
                        .accessibilityHint("Asks for Face ID or your passcode first.")
                    } else {
                        Link(destination: card.url) {
                            Label("Answer", systemImage: "arrow.up.forward.app").labelStyle(LiveIconLabel(gap: 7, iconSize: 15))
                                .frame(maxWidth: .infinity, minHeight: 40)
                        }
                        .buttonStyle(LiveFillButton(fill: LiveInk.islandAllow, ink: .white, height: 40, size: 15))
                        .accessibilityLabel("Answer in Eden Code")
                    }
                }
                // (2, not 10: the buttons' 44 pt targets take the other 4)
                .padding(.top, 2)
            }
            .padding(.horizontal, 8)
        case .working:
            VStack(alignment: .leading, spacing: 0) {
                Text(card.title)
                    .font(type(16, .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text([card.step, card.spentShort].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(type(14))
                    .foregroundStyle(LiveInk.islandSoft.opacity(0.6))
                    .lineLimit(1)
                    .padding(.top, 2)
                HStack(spacing: 14) {
                    if let progress = card.progress {
                        LiveBar(value: progress, track: LiveInk.islandBlue.opacity(0.26), tint: LiveInk.islandBlue)
                    } else {
                        Spacer(minLength: 0)
                    }
                    if let session = card.session {
                        Button(intent: StopSessionIntent(session: session)) {
                            Label("Stop", systemImage: "stop.fill").labelStyle(LiveIconLabel(gap: 7, iconSize: 12))
                                .padding(.leading, 13)
                                .padding(.trailing, 16)
                        }
                        .buttonStyle(LiveFillButton(fill: LiveInk.islandButton, ink: .white, height: 40, size: 15))
                        .accessibilityLabel("Stop \(card.title)")
                    }
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 8)
        case .done:
            VStack(alignment: .leading, spacing: 2) {
                Text(card.doneTitle)
                    .font(type(16, .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                ForEach(Array(card.doneLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(type(14))
                        .foregroundStyle(LiveInk.islandSoft.opacity(0.6))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
        }
    }
}

/// The minimal island: a ring that fills as the to-dos get done, round the small mark
/// (orange while it asks).
struct IslandRing: View {
    var card: LiveCard

    var body: some View {
        let tint = card.phase == .asking ? LiveInk.islandOrange : LiveInk.islandBlue
        ZStack {
            Circle().stroke(tint.opacity(0.28), lineWidth: 2.6)
            Circle()
                .trim(from: 0, to: card.phase == .asking ? 1 : (card.progress ?? 0))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            IslandMark(size: 12, asking: card.phase == .asking)
        }
        .frame(width: 25, height: 25)
        .accessibilityElement()
        .accessibilityLabel(card.phase == .asking ? "\(card.title) needs your OK" : card.title)
    }
}
