import SwiftUI

/// Settings (from the drawer's gear): the Macs (switch, pair another, unpair), how away-from-home works, spoken
/// replies, Live Activities, and (on the iPad) the usage glance in full: the iPhone's is the Usage page.
struct SettingsView: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var removing: Pairing?
    /// Whether Face ID (or the passcode) can check the owner here: re-read on coming back,
    /// as the owner may have set a passcode in iOS's Settings meanwhile (R2-62).
    @State private var lock = OwnerCheck.Lock.ask

    var body: some View {
        @Bindable var store = store
        Form {
            if let note = OwnerCheck.passcodeNote(lock, device: device) {
                Section {
                    Label(note, systemImage: "lock.trianglebadge.exclamationmark")
                        .foregroundStyle(EdenTheme.ink)
                        .accessibilityIdentifier("passcode-note")
                }
            }
            Section {
                ForEach(store.macs, id: \.baseURL) { mac in
                    let inUse = store.current.map { PairingStore.same($0, mac) } ?? false
                    Button { store.select(mac) } label: {
                        HStack {
                            Image(systemName: "desktopcomputer").foregroundStyle(EdenTheme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mac.macLabel).foregroundStyle(EdenTheme.ink)
                                Text([mac.address, mac.shortFingerprint].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(EdenTheme.muted)
                            }
                            Spacer()
                            if inUse {
                                Image(systemName: "checkmark").foregroundStyle(EdenTheme.accent)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    // (VoiceOver says which Mac is in use: the checkmark alone said nothing.)
                    .accessibilityAddTraits(inUse ? .isSelected : [])
                    .accessibilityValue(inUse ? "In use" : "")
                    .swipeActions { Button("Unpair", role: .destructive) { removing = mac } }
                }
                Button { store.showPairing = true } label: { Label("Pair another Mac", systemImage: "plus").foregroundStyle(EdenTheme.accent) }
            } header: {
                heading("Macs")
            } footer: {
                // (On the wallpaper itself: iOS's own grey for these is too faint there.)
                Text("Away from home, Eden Code reaches your Mac through Eden’s encrypted relay when this iPhone is signed in to your Eden account in the Eden app, or over Tailscale.")
                    .foregroundStyle(EdenTheme.muted)
            }
            textSize
            Section {
                Toggle("Read replies aloud as they come", isOn: $store.speakReplies)
            } header: {
                heading("Reading aloud")
            }
            Section {
                Toggle("Live Activities for running sessions", isOn: $store.liveActivitiesOn)
            } header: {
                heading("Lock Screen")
            }
            // (The iPad: the Mac's own window, or the iPad's layout. "Use the iPad Layout" on the
            // window's error turns it off; this turns it back on once the Mac is updated.)
            if UIDevice.current.userInterfaceIdiom == .pad && !store.demo {
                Section {
                    Toggle("Show your Mac’s Eden Code window", isOn: $store.useMacWindow)
                } header: {
                    heading("iPad")
                } footer: {
                    Text("Off: the iPad’s own layout. Your Mac’s window needs Eden Code updated on your Mac.")
                        .foregroundStyle(EdenTheme.muted)
                }
            }
            // (On the iPhone it's the Usage page's, from its button on the home: the iPad keeps it here.)
            if let usage = store.usage, store.split {
                Section(header: heading("Usage")) {
                    LabeledContent("Today", value: Money.text(usage.today))
                    if usage.dayCap > 0 { LabeledContent("Daily cap", value: Money.text(usage.dayCap)) }
                    LabeledContent("Last 7 days", value: Money.text(usage.week))
                    // (Every subscription's limit, each named with its provider and account
                    // when the Mac sends more than one: "Codex 5-hour limit", 9%.)
                    ForEach(Array(usage.windows.enumerated()), id: \.offset) { _, window in
                        LabeledContent(UsageText.fullLabel(window, among: usage.windows), value: UsageText.short(window))
                    }
                }
            }
            Section {
                LabeledContent("Version") {
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0").foregroundStyle(EdenTheme.muted)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(EdenBackground())
        .navigationTitle("Settings")
        .task { await store.refreshUsage() }
        .onAppear { lock = OwnerCheck.lock() }
        .onChange(of: phase) { _, now in if now == .active { lock = OwnerCheck.lock() } }
        .confirmationDialog("Unpair \(removing?.macLabel ?? "this Mac")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { if let removing { store.remove(removing) } }
        } message: {
            Text("Eden Code on this iPhone forgets it. Remove the device on the Mac too, in Settings › iPhone & Watch.")
        }
    }

    private var device: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

    /// Text size on top of the device's own (R3-85): a step at a time, from the smallest size
    /// to the largest accessibility one, the device's size by default. The screens redraw at
    /// each step, this one too.
    private var textSize: some View {
        let system = EdenType.shown.system
        let range = EdenType.stepRange(system: system)
        let steps = EdenType.steps(store.textSteps, within: system)
        let said = EdenType.stepsSaid(steps, device: device)
        return Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(said).foregroundStyle(EdenTheme.ink)
                    .accessibilityHidden(true)
                HStack(spacing: 12) {
                    Image(systemName: "textformat.size.smaller").foregroundStyle(EdenTheme.muted)
                        .accessibilityHidden(true)
                    Slider(value: Binding(get: { Double(steps) }, set: { store.textSteps = Int($0.rounded()) }),
                           in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                        .tint(EdenTheme.accentFill)
                        .accessibilityLabel("Text size")
                        .accessibilityValue(said)
                        .accessibilityIdentifier("text-size")
                    Image(systemName: "textformat.size.larger").foregroundStyle(EdenTheme.muted)
                        .accessibilityHidden(true)
                }
            }
            if steps != 0 {
                Button("Use This \(device)’s Text Size") { store.textSteps = 0 }
                    .foregroundStyle(EdenTheme.accent)
            }
        } header: {
            heading("Text size")
        } footer: {
            Text("On top of the text size in the \(device)’s Settings › Display & Brightness.")
                .foregroundStyle(EdenTheme.muted)
        }
    }

    /// A section's heading, on the wallpaper itself: iOS's own grey for these is too faint there.
    private func heading(_ words: String) -> some View {
        Text(words).foregroundStyle(EdenTheme.muted)
    }
}
