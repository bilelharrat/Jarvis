import SwiftUI

/// "Opus 5.5 · Medium ›": the small label above the input box (the redesign's 5 A, 05.css
/// .model-label), drawn as the new-task bar's label is (NewTaskBar's ModelLabelButton: the same
/// capsule, type and colours), with the mode after them when it's Plan or Bypass (Bypass in
/// orange). A tap opens the model, effort and mode sheet.
struct ModelLabel: View {
    var text: ModelLabelText
    var action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let dark = scheme == .dark
        Button(action: action) {
            HStack(spacing: 6) {
                words(dark)
                    // (At the largest text sizes the words wrap rather than end in "…".)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right")
                    .font(.eden(size: 9, weight: .bold))
                    .foregroundStyle(EdenTheme.chevron)
                    .padding(.leading, 1)
            }
            .font(.eden(size: 13, weight: .semibold))
            .foregroundStyle(ComposerInk.ink2(dark))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(minHeight: 30)
            .background(Capsule().fill(dark ? Color.white.opacity(0.07) : EdenTheme.ink.opacity(0.05)))
            .overlay(Capsule().strokeBorder(dark ? Color.white.opacity(0.1) : EdenTheme.ink.opacity(0.09), lineWidth: 0.5))
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.96))
        .padding(.vertical, -7)
        .accessibilityLabel("Model, effort and mode: \(text.spoken)")
        .accessibilityHint("Opens the model, effort and mode")
        .accessibilityIdentifier("model-label")
    }

    /// "Opus 5.5 · Medium · Bypass" as one text (so it can wrap), the dots quieter and Bypass orange.
    private func words(_ dark: Bool) -> Text {
        // (A three-per-em space each side: the mockup's 5 pt around the dot.)
        let dot = Text("\u{2004}·\u{2004}").fontWeight(.regular).foregroundStyle(ComposerInk.subtle(dark))
        var line = Text(text.model)
        if !text.effort.isEmpty { line = Text("\(line)\(dot)\(Text(text.effort))") }
        if !text.mode.isEmpty {
            let mode = Text(text.mode).foregroundStyle(text.risky ? EdenTheme.needsInk : ComposerInk.ink2(dark))
            line = Text("\(line)\(dot)\(mode)")
        }
        return line
    }
}

/// The model, effort and mode in one sheet (05-composer-a-2): Model Router and the first
/// models, More models for the rest; the effort in five steps; the modes with what each does,
/// Bypass permissions behind Face ID. A pick applies at once (the Mac takes it from the
/// session's next step) and the sheet stays open; Done closes it. Values in, picks out, so the
/// new-task bar's sheet can be this one too.
struct SessionSettingsSheet: View {
    var title = "This session"
    var subtitle = "Applies from the next step"
    var models: [PhoneOptions.Model]
    var modelRef: String
    var efforts: [String]
    var effort: String
    /// Model Router picks the effort for each message: the efforts are shown, not picked.
    var effortLocked = false
    var modes: [PhoneOptions.Mode]
    var mode: String
    var onModel: (PhoneOptions.Model) -> Void
    var onEffort: (String) -> Void
    var onMode: (String) -> Void
    /// The session's Claude account, when one runs it (2026-11-20): a row under the models
    /// opens the accounts. nil (another model, a new session, an older Mac): no row.
    var claude: PhoneClaude? = nil
    var accountPicking: String?? = nil
    var onAccount: (String?) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Picks shown at once, before the Mac's answer brings them back.
    @State private var pickedModel: String?
    @State private var pickedEffort: String?
    @State private var pickedMode: String?

    private var shownModel: String { pickedModel ?? modelRef }
    private var shownEffort: String { pickedEffort ?? effort }
    private var shownMode: String { pickedMode ?? mode }

    var body: some View {
        let split = SessionSettings.split(models, current: shownModel)
        NavigationStack {
            List {
                Section {
                    if models.isEmpty {
                        Text("Your Mac hasn’t sent its models yet.").foregroundStyle(EdenTheme.muted)
                    }
                    ForEach(split.top) { model in modelRow(model) }
                    if !split.more.isEmpty {
                        NavigationLink {
                            moreModels(split.more)
                        } label: {
                            HStack(spacing: 8) {
                                Text("More models").font(.eden(size: 16)).foregroundStyle(EdenTheme.ink)
                                Spacer(minLength: 8)
                                Text(SessionSettings.moreSummary(split.more))
                                    .font(.eden(size: 15))
                                    .foregroundStyle(EdenTheme.muted)
                                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                        .listRowInsets(Self.rowInsets)
                        .accessibilityLabel("More models: \(SessionSettings.moreSummary(split.more))")
                    }
                    if let claude {
                        ClaudeAccountLink(claude: claude, picking: accountPicking, onPick: onAccount)
                    }
                } header: {
                    header("Model")
                }
                if !efforts.isEmpty {
                    Section {
                        effortPicker
                    } header: {
                        header("Effort")
                    } footer: {
                        Text(effortLocked ? "Model Router picks the effort for each message." : SessionSettings.effortNote(shownEffort))
                            .font(.eden(size: 13))
                            .foregroundStyle(EdenTheme.muted)
                    }
                }
                Section {
                    ForEach(modes) { mode in modeRow(mode) }
                } header: {
                    header("Mode")
                }
            }
            .listStyle(.insetGrouped)
            // (05.css: 44 pt rows, 11 pt above and below their words, the sections close.)
            .listSectionSpacing(.compact)
            .environment(\.defaultMinListRowHeight, 44)
            .scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(title).font(Self.barFont(17, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                        Text(subtitle).font(Self.barFont(12)).foregroundStyle(EdenTheme.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("settings-done")
                }
            }
        }
        .onChange(of: modelRef) { _, _ in pickedModel = nil }
        .onChange(of: effort) { _, _ in pickedEffort = nil }
        .onChange(of: mode) { _, _ in pickedMode = nil }
    }

    // MARK: - Model

    private func modelRow(_ model: PhoneOptions.Model) -> some View {
        let note = model.note.isEmpty ? (model.needsKey ? "Needs a key on your Mac" : "") : model.note
        return choice(model.name, note: note, bold: model.router, chosen: model.ref == shownModel) {
            pickedModel = model.ref
            onModel(model)
        }
        .disabled(model.needsKey)
        .opacity(model.needsKey ? 0.45 : 1)
    }

    /// The rest, by provider (ModelMenu's headings); a pick comes back to the sheet.
    private func moreModels(_ sections: [ModelMenu.Section]) -> some View {
        MoreModels(sections: sections, chosen: shownModel) { model in
            pickedModel = model.ref
            onModel(model)
        }
    }

    // MARK: - Effort

    @ViewBuilder private var effortPicker: some View {
        if typeSize.isAccessibilitySize {
            // (Five words don't fit one row at the largest sizes: a row each.)
            ForEach(efforts, id: \.self) { value in
                choice(CodeEfforts.name(value), note: "", chosen: value == shownEffort) { pickEffort(value) }
                    .disabled(effortLocked)
            }
        } else {
            Picker("Effort", selection: Binding(get: { shownEffort }, set: { pickEffort($0) })) {
                ForEach(efforts, id: \.self) { Text(CodeEfforts.name($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(effortLocked)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .accessibilityIdentifier("effort-picker")
        }
    }

    private func pickEffort(_ value: String) {
        guard value != shownEffort, !effortLocked else { return }
        pickedEffort = value
        onEffort(value)
    }

    // MARK: - Mode

    private func modeRow(_ item: PhoneOptions.Mode) -> some View {
        let chosen = item.id == shownMode
        let bypass = item.id == "auto"
        return Button {
            guard SessionSettings.pickable(item.id), item.id != shownMode else { return }
            // (Bypass asks for Face ID first: the check moves once the Mac has taken it.)
            if !bypass { pickedMode = item.id }
            onMode(item.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: bypass ? "exclamationmark.shield" : CodeModes.symbol(item.id))
                    .font(.eden(size: 18))
                    .foregroundStyle(bypass ? EdenTheme.needsInk : EdenTheme.accent)
                    .frame(width: 26)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.eden(size: 16)).foregroundStyle(EdenTheme.ink)
                    let note = SessionSettings.modeNote(item.id)
                    if !note.isEmpty { Text(note).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted) }
                }
                Spacer(minLength: 8)
                if chosen {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(EdenTheme.accent)
                } else if bypass {
                    Image(systemName: "faceid").font(.eden(size: 17)).foregroundStyle(EdenTheme.muted)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowInsets(Self.rowInsets)
        .disabled(!SessionSettings.pickable(item.id))
        .accessibilityElement(children: .combine)
        .accessibilityLabel([item.name, SessionSettings.modeNote(item.id), bypass && !chosen ? "Face ID first" : ""]
            .filter { !$0.isEmpty }.joined(separator: ". "))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - A row

    private func choice(_ title: String, note: String, bold: Bool = false, chosen: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.eden(size: 16, weight: bold ? .semibold : .regular)).foregroundStyle(EdenTheme.ink)
                    if !note.isEmpty { Text(note).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted) }
                }
                Spacer(minLength: 8)
                if chosen {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(EdenTheme.accent)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowInsets(Self.rowInsets)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }

    /// A row's words: 11 pt above and below, 16 at the sides (05.css .pick-row).
    static let rowInsets = EdgeInsets(top: 11, leading: 16, bottom: 11, trailing: 16)

    /// The bar's title and subtitle: grown with the text as .eden is, but no further than at
    /// xxxLarge, where iOS's own bar titles stop (at the largest sizes the two ran over the
    /// list and the second was cut, "Applies from the…"). (.eden scales by EdenType, so a
    /// .dynamicTypeSize cap doesn't reach it.)
    static func barFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: min(EdenType.scaled(size), EdenType.scaled(size, at: .extraExtraExtraLarge)), weight: weight)
    }

    /// A section's heading, as 05.css draws it (.pick-h: 15 pt semibold, muted, as written).
    private func header(_ words: String) -> some View {
        Text(words)
            .font(.eden(size: 15, weight: .semibold))
            .foregroundStyle(EdenTheme.muted)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// More models: every other model, under its provider's heading; one that needs a key on the
/// Mac is shown, dimmed. A pick comes back to the sheet.
private struct MoreModels: View {
    var sections: [ModelMenu.Section]
    var chosen: String
    var onPick: (PhoneOptions.Model) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(sections) { section in
                Section(section.title) {
                    ForEach(section.models) { model in
                        let note = model.note.isEmpty ? (model.needsKey ? "Needs a key on your Mac" : "") : model.note
                        Button {
                            onPick(model)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.name).font(.eden(size: 17)).foregroundStyle(EdenTheme.ink)
                                    if !note.isEmpty { Text(note).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted) }
                                }
                                Spacer(minLength: 8)
                                if model.ref == chosen {
                                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(EdenTheme.accent)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(model.needsKey)
                        .opacity(model.needsKey ? 0.45 : 1)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(model.ref == chosen ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .navigationTitle("More models")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The sheet for one session: its model, effort and mode as its model has them now, and the
/// picks sent through it (Bypass behind Face ID: SessionModel.setModeLikeTheWindow).
struct SessionSettingsFor: View {
    let model: SessionModel
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        let view = model.view
        let options = store.options
        SessionSettingsSheet(
            models: options.models,
            modelRef: view.router ? ModelMenu.routerRef : (ModelMenu.current(options.models, ref: view.model, label: view.modelLabel)?.ref ?? view.model),
            efforts: options.efforts.isEmpty ? CodeEfforts.all : options.efforts,
            effort: view.effort,
            effortLocked: view.router,
            modes: SessionSettings.modes(options.modes, current: view.mode),
            mode: view.mode,
            onModel: { picked in Task { await model.setModel(picked) } },
            onEffort: { picked in Task { await model.setEffort(picked) } },
            onMode: { picked in Task { await model.setMode(picked) } },
            claude: view.claude,
            accountPicking: model.pickingAccount,
            onAccount: { picked in Task { await model.setAccount(picked) } }
        )
    }
}
