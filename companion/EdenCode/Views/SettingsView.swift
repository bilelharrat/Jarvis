import SwiftUI

/// Settings (from the drawer's gear): the Macs (switch, pair another, unpair), how away-from-home works, spoken
/// replies, Live Activities, and (on the iPad) the usage glance in full: the iPhone's is the Usage page.
struct SettingsView: View {
    @Environment(EdenCodeStore.self) private var store
    @State private var removing: Pairing?

    var body: some View {
        @Bindable var store = store
        Form {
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
        .confirmationDialog("Unpair \(removing?.macLabel ?? "this Mac")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Unpair", role: .destructive) { if let removing { store.remove(removing) } }
        } message: {
            Text("Eden Code on this iPhone forgets it. Remove the device on the Mac too, in Settings › iPhone & Watch.")
        }
    }

    /// A section's heading, on the wallpaper itself: iOS's own grey for these is too faint there.
    private func heading(_ words: String) -> some View {
        Text(words).foregroundStyle(EdenTheme.muted)
    }
}
