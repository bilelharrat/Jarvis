import PhotosUI
import SwiftUI

/// The iPhone's input box (the redesign's 5 A, the owner's pick, 2026-11-11; 05.css): + for
/// pictures, the text (one line that grows), the mic and one round button: Talk while the box
/// is empty, Send once something is typed; while the session works, Stop while it's empty and
/// Steer (into the running step) once words are typed, with Queue instead above it. Above the
/// box, the small "Opus 5.5 · Medium ›" label opens one sheet for the model, effort and mode
/// (the orb and its drawer of pills are gone). With a card waiting, the box stays and reads
/// "Or say what to do instead…": what's typed goes back as the card's answer. The iPad keeps
/// Eden chat's own bar (EdenComposer).
///
/// A key typed draws the field alone (PhoneComposerField reads the text; this reads `blank`,
/// which changes at the first letter and the last), never the box or the screen.
struct PhoneComposer: View {
    let draft: ComposerDraft
    var working: Bool
    /// A card waits that takes words (the input box answers it).
    var answering = false
    /// What the box says then: "Or say what to do instead…" (PhoneCard.boxPrompt).
    var answerPrompt = "Or say what to do instead…"
    var label: ModelLabelText
    /// The label's row (hidden while a card waits: the card sits right on the box, 04-approval-a).
    var showsLabel = true
    var dictating: Bool
    var talking: Bool
    var attachments: Int
    var onSend: () -> Void
    var onSteer: () -> Void
    var onQueue: () -> Void
    var onStop: () -> Void
    var onDictate: () -> Void
    var onTalk: () -> Void
    var onSettings: () -> Void
    var onPictures: ([PhotosPickerItem]) -> Void

    @FocusState private var focused: Bool
    @State private var picked: [PhotosPickerItem] = []
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The sessions drawer opening over the screen: the keyboard goes (EdenComposer's reason).
    @Environment(\.drawerShowing) private var drawerShowing

    private var dark: Bool { scheme == .dark }

    var body: some View {
        let _ = BodyCount.tick("PhoneComposer")
        let button = ComposerButton.of(blank: draft.blank, pictures: attachments, working: working, answering: answering)
        VStack(spacing: 0) {
            if showsLabel || button == .steer {
                above(queue: button == .steer)
                    .padding(.leading, 4)
                    .padding(.trailing, 2)
                    .padding(.bottom, 6)
            }
            box(button)
        }
        .padding(.horizontal, 8)
        .animation(.easeOut(duration: 0.15), value: button)
        .animation(.easeOut(duration: 0.2), value: focused)
        .onChange(of: drawerShowing) { _, open in
            if open { focused = false }
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            onPictures(items)
            picked = []
        }
        #if DEBUG
        .onAppear {
            if EdenDebug.focus { focused = true }
        }
        #endif
    }

    // MARK: - The line above: the model label, Queue instead

    /// (At the largest text sizes the two go one above the other, rather than cut short.)
    @ViewBuilder private func above(queue: Bool) -> some View {
        if typeSize.isAccessibilitySize {
            // (14 apart: each one's 44 pt target reaches 7 past its capsule, and they overlapped.)
            VStack(alignment: .leading, spacing: 14) {
                if showsLabel { ModelLabel(text: label, action: openSettings) }
                if queue { queueButton }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                if showsLabel { ModelLabel(text: label, action: openSettings) }
                Spacer(minLength: 0)
                if queue { queueButton.transition(.opacity.combined(with: .scale(scale: 0.92))) }
            }
        }
    }

    private func openSettings() {
        focused = false
        onSettings()
    }

    /// "Queue instead": the words go in after the step under way, as the Mac's composer queues
    /// them (05.css .queue-btn).
    private var queueButton: some View {
        Button(action: onQueue) {
            HStack(spacing: 6) {
                Image(systemName: "clock").font(.eden(size: 13, weight: .semibold))
                Text("Queue instead").lineLimit(typeSize.isAccessibilitySize ? 2 : 1).fixedSize(horizontal: false, vertical: true)
            }
            .font(.eden(size: 13, weight: .semibold))
            .foregroundStyle(ComposerInk.accentInk(dark))
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .padding(.vertical, 4)
            .frame(minHeight: 30)
            .background(Capsule().fill(ComposerInk.accent(dark).opacity(0.12)))
            .overlay(Capsule().strokeBorder(ComposerInk.accent(dark).opacity(0.32), lineWidth: 0.5))
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .padding(.vertical, -7)
        .accessibilityLabel("Queue instead")
        .accessibilityHint("Sends it once the session finishes this step")
    }

    // MARK: - The box: + · the text · the mic · the round button

    private func box(_ button: ComposerButton) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            plus
            PhoneComposerField(draft: draft, focus: $focused, prompt: prompt, dark: dark)
            mic
            round(button)
        }
        .padding(EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 10))
        .modifier(ComposerGlass(focused: focused, dark: dark))
    }

    private var prompt: String {
        if answering { return answerPrompt }
        return working ? "Steer or reply…" : "Message Eden Code…"
    }

    private var plus: some View {
        PhotosPicker(selection: $picked, maxSelectionCount: 6, matching: .images) {
            PlusGlyph().stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round)).frame(width: 15, height: 15)
                .foregroundStyle(ComposerInk.ink(dark))
                .frame(width: 30, height: 30)
                .background(Circle().fill(ComposerInk.ink(dark).opacity(0.07)))
                .overlay(Circle().strokeBorder(ComposerInk.ink(dark).opacity(0.10), lineWidth: 0.5))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .padding(-7)
        .padding(.bottom, 1)
        .accessibilityLabel(attachments > 0 ? "Add pictures, \(attachments) added" : "Add pictures")
    }

    private var mic: some View {
        Button(action: onDictate) {
            MicGlyph().stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).frame(width: 15, height: 15)
                .foregroundStyle(dictating ? ComposerInk.accentInk(dark) : ComposerInk.ink(dark))
                .frame(width: 30, height: 30)
                .background(Circle().fill(dictating ? ComposerInk.accent(dark).opacity(0.13) : .clear))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.94))
        .padding(-7)
        .padding(.bottom, 1)
        .accessibilityLabel(dictating ? "Stop dictating" : "Dictate")
    }

    /// The one round button (Steer is a capsule: its word says where the message goes).
    @ViewBuilder private func round(_ button: ComposerButton) -> some View {
        switch button {
        case .steer:
            Button(action: onSteer) {
                HStack(spacing: 6) {
                    SteerGlyph().stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)).frame(width: 14, height: 14)
                    // (Its word whole at every size: the text beside it gives way.)
                    Text("Steer").font(.eden(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                }
                .foregroundStyle(ComposerInk.ink(dark))
                .padding(.leading, 11)
                .padding(.trailing, 13)
                .frame(minHeight: 32)
                .background(Capsule().fill(ComposerInk.accent(dark)))
                .overlay(Capsule().strokeBorder(Self.sheen, lineWidth: 1))
                .shadow(color: ComposerInk.accent(dark).opacity(0.3), radius: 1, y: 1)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(PressScale(scale: 0.94))
            .padding(.vertical, -6)
            .padding(.leading, 2)
            .padding(.bottom, 1)
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
            .accessibilityLabel("Steer: send into the running step")
        case .stop:
            circle(label: "Stop", fill: ComposerInk.ink(dark), action: onStop) {
                RoundedRectangle(cornerRadius: 2).fill(ComposerInk.surface(dark)).frame(width: 9, height: 9)
            }
        case .send:
            circle(label: "Send", fill: ComposerInk.accent(dark), action: onSend) {
                SendGlyph().fill(ComposerInk.ink(dark)).frame(width: 15, height: 15)
            }
        case .talk:
            circle(label: talking ? "Stop reading" : "Read the last reply aloud", fill: ComposerInk.accent(dark), action: onTalk) {
                if talking {
                    RoundedRectangle(cornerRadius: 2).fill(ComposerInk.ink(dark)).frame(width: 9, height: 9)
                } else {
                    TalkGlyph().stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round)).foregroundStyle(ComposerInk.ink(dark))
                        .frame(width: 16, height: 16)
                }
            }
        }
    }

    private func circle(label: String, fill: Color, action: @escaping () -> Void, @ViewBuilder glyph: () -> some View) -> some View {
        Button(action: action) {
            ZStack {
                Circle().fill(fill)
                glyph()
            }
            .frame(width: 32, height: 32)
            .overlay(Circle().strokeBorder(Self.sheen, lineWidth: 1))
            .shadow(color: fill.opacity(0.3), radius: 1, y: 1)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.94))
        .padding(-6)
        .padding(.leading, 2)
        .padding(.bottom, 1)
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .accessibilityLabel(label)
    }

    /// The button's light top edge (Eden chat's .send).
    private static let sheen = LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0), .init(color: .clear, location: 0.12)],
                                              startPoint: .top, endPoint: .bottom)
}

/// The input box's text, a view of its own: the only one that reads what's typed.
private struct PhoneComposerField: View {
    let draft: ComposerDraft
    var focus: FocusState<Bool>.Binding
    var prompt: String
    var dark: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("PhoneComposerField")
        @Bindable var draft = draft
        // At the largest text sizes a field's own prompt stays on one line, cut short ("Or say
        // what to d…"): there it's drawn behind the field instead, wrapping (NewTaskField's way).
        let wraps = typeSize.isAccessibilitySize
        ZStack(alignment: .topLeading) {
            if wraps && draft.text.isEmpty {
                placeholder
                    // (All its lines: squeezed, it was cut to "Or say what to do instea…".)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
            }
            TextField("", text: $draft.text, prompt: wraps ? nil : placeholder, axis: .vertical)
                .font(.eden(size: 16))
                .foregroundStyle(ComposerInk.ink(dark))
                .tint(ComposerInk.accent(dark))
                // (Three lines at the largest text sizes, then it scrolls: six there hid the
                // whole transcript behind the box.)
                .lineLimit(wraps ? 1...3 : 1...6)
                .padding(.vertical, 5)
                .frame(minHeight: 34)
                .focused(focus)
                // (The keyboard's key is return, as 05-composer-a-1 has it: in a box that grows it
                // starts a new line; the box's own button sends.)
                .accessibilityLabel("Message Eden Code")
                // (Under a card, what typing does: "Or say what to do instead…".)
                .accessibilityHint(wraps || prompt.hasPrefix("Or ") ? prompt : "")
        }
        .modifier(TapFocuses(on: wraps, focus: focus))
    }

    private var placeholder: Text {
        Text(prompt).font(.eden(size: 14.5)).foregroundStyle(ComposerInk.subtle(dark))
    }

    /// (The wrapped prompt reaches below the empty field's one line: a tap there takes the
    /// keyboard too.)
    private struct TapFocuses: ViewModifier {
        var on: Bool
        var focus: FocusState<Bool>.Binding

        func body(content: Content) -> some View {
            if on {
                content.contentShape(.rect).onTapGesture { focus.wrappedValue = true }
            } else {
                content
            }
        }
    }
}

/// The input box's glass, as Eden chat's bar has it: clear glass at rest, the solid surface
/// while typing (no blur under the keys), a bright rim and, while typing, the accent ring.
struct ComposerGlass: ViewModifier {
    var focused: Bool
    var dark: Bool

    func body(content: Content) -> some View {
        content
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(rim)
            .background(ring)
            .shadow(color: .black.opacity(dark ? 0.6 : 0.16), radius: dark ? 11 : 8, y: dark ? 14 : 10)
    }

    @ViewBuilder private var fill: some View {
        if focused {
            ComposerInk.surface(dark)
        } else {
            ZStack {
                Rectangle().fill(.ultraThinMaterial).opacity(dark ? 0.55 : 0.6)
                LinearGradient(colors: [.white.opacity(dark ? 0.075 : 0.34), .white.opacity(dark ? 0.02 : 0.16)], startPoint: .top, endPoint: .bottom)
            }
        }
    }

    private var rim: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(dark ? 0.1 : 0.45), lineWidth: 0.5)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(dark ? 0.16 : 0.75), location: 0), .init(color: .clear, location: 0.06)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var ring: some View {
        if focused {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(ComposerInk.accent(dark).opacity(0.42), lineWidth: 1)
                .padding(-0.5)
                .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(ComposerInk.glow(dark).opacity(0.12)).padding(-4))
        } else {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.black.opacity(dark ? 0.55 : 0.09), lineWidth: 0.5)
                .padding(-0.25)
        }
    }
}
