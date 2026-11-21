import SwiftUI

// A session's Claude account on the phone (2026-11-20): the banner over the input box while
// its messages wait, the messages that wait in the chat, and the account picker (in the model
// sheet, under the models; from the banner's Switch account; on the iPad, under its model list).

/// Over the input box while the session's messages wait: why, when it frees up, how many wait,
/// and Switch account when another Claude account may free it now.
struct HoldBanner: View {
    var hold: PhoneHold
    var claude: PhoneClaude?
    var onSwitch: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = AccountText.banner(hold, claude: claude)
        let spoken = AccountText.banner(hold, claude: claude, spoken: true)
        // (At the largest text sizes the words take the width, the button goes under them.)
        let big = typeSize.isAccessibilitySize
        let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: "pause.circle.fill")
                    .font(.eden(size: 16, weight: .semibold))
                    .foregroundStyle(EdenTheme.needsInk)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(words.title)
                        .font(.eden(size: 14, weight: .semibold))
                        .foregroundStyle(EdenTheme.ink)
                    if !words.detail.isEmpty {
                        Text(words.detail)
                            .font(.eden(size: 12.5))
                            .foregroundStyle(EdenTheme.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: big ? .infinity : nil, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([spoken.title, spoken.detail].filter { !$0.isEmpty }.joined(separator: ". "))
            .accessibilityIdentifier("hold-words")
            if !big { Spacer(minLength: 0) }
            if words.switchable {
                Button(action: onSwitch) {
                    Text(AccountText.switchAccount)
                        .font(.eden(size: 14, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: !big, vertical: true)
                        .frame(minHeight: 30)
                }
                .buttonStyle(.glassProminent)
                .tint(EdenTheme.accentFill)
                .accessibilityHint("Picks another Claude account for this session")
                .accessibilityIdentifier("hold-switch-account")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .gGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hold-banner")
    }
}

/// A message that waits on the Mac for the session to take it: the owner's bubble, drawn hollow,
/// with "Waiting" (or "Waiting · on hold") under it.
struct WaitingBubble: View {
    var text: String
    var held: Bool
    var inner: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(text)
                .font(.eden(size: 16))
                .lineSpacing(2.5)
                .foregroundStyle(EdenTheme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(EdenTheme.accentFill.opacity(0.1))
                        .overlay {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(EdenTheme.accentFill.opacity(0.65), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                        }
                }
            HStack(spacing: 4) {
                Image(systemName: "clock")
                Text(AccountText.waitingTag(held: held))
            }
            .font(.eden(size: 11.5, weight: .medium))
            .foregroundStyle(held ? EdenTheme.needsInk : EdenTheme.muted)
            .padding(.trailing, 6)
        }
        .frame(maxWidth: inner * 0.78 + 28, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(held ? "Waiting, on hold" : "Waiting to send"): \(text)")
        .accessibilityIdentifier("waiting-message")
    }
}

/// The messages that wait, under the chat, oldest first; "and 2 more" past the ones the Mac sent.
struct WaitingMessages: View {
    var queue: [PhoneView.Queued]
    var queued: Int
    var held: Bool
    var inner: CGFloat

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            ForEach(queue) { item in WaitingBubble(text: item.text, held: held, inner: inner) }
            if queued > queue.count {
                Text("and \(queued - queue.count) more waiting")
                    .font(.eden(size: 12))
                    .foregroundStyle(EdenTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, 6)
            }
        }
    }
}

/// The account picker's rows: Automatic, then every account with its week, the one picked
/// checked. A pick goes to the Mac at once.
struct ClaudeAccountRows: View {
    var claude: PhoneClaude
    /// A pick on its way to the Mac (nil inside: Automatic): checked at once.
    var picking: String??
    var onPick: (String?) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var chosen: String? {
        if let picking { return picking }
        return claude.pinned
    }

    var body: some View {
        row(title: AccountText.automatic, note: AccountText.automaticNote(claude), spokenNote: AccountText.automaticNote(claude),
            meter: nil, stopped: false, chosen: chosen == nil, enabled: true, id: "account-automatic") { onPick(nil) }
        ForEach(claude.accounts) { account in
            row(title: account.name,
                note: AccountText.note(account, stop: claude.weekStop),
                spokenNote: AccountText.note(account, stop: claude.weekStop, spoken: true),
                meter: account.signedIn ? account.weekUsed : nil,
                stopped: account.stopped,
                chosen: chosen == account.id,
                enabled: AccountText.pickable(account),
                id: "account-\(account.id.isEmpty ? "own" : account.id)") { onPick(account.id) }
        }
    }

    private func row(title: String, note: String, spokenNote: String, meter: Double?, stopped: Bool, chosen: Bool, enabled: Bool,
                     id: String, pick: @escaping () -> Void) -> some View {
        Button {
            if !chosen { pick() }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.eden(size: 16))
                        .foregroundStyle(EdenTheme.ink)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
                    if !note.isEmpty {
                        Text(note)
                            .font(.eden(size: 13))
                            .foregroundStyle(stopped ? EdenTheme.needsInk : EdenTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let meter {
                        WeekMeter(used: meter, warn: stopped)
                            .padding(.top, 3)
                    }
                }
                Spacer(minLength: 8)
                if chosen {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(EdenTheme.accent)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .listRowInsets(SessionSettingsSheet.rowInsets)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, spokenNote].filter { !$0.isEmpty }.joined(separator: ". "))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(id)
    }
}

/// An account's week as a thin bar: blue, orange once past the stop.
private struct WeekMeter: View {
    var used: Double
    var warn: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(EdenTheme.ink.opacity(0.1))
                Capsule().fill(warn ? EdenTheme.needsInk : EdenTheme.accent)
                    .frame(width: max(4, geo.size.width * min(1, max(0, used))))
            }
        }
        .frame(height: 4)
        .frame(maxWidth: 220)
        .accessibilityHidden(true)
    }
}

/// The account picker as a list (the model sheet's Claude account row opens it; the banner's
/// Switch account opens it in its own sheet).
struct ClaudeAccountList: View {
    var claude: PhoneClaude
    var picking: String??
    var onPick: (String?) -> Void

    var body: some View {
        List {
            Section {
                ClaudeAccountRows(claude: claude, picking: picking, onPick: onPick)
            } footer: {
                Text("Messages held by the weekly stop go on the account you pick. The stop is set on your Mac, in Settings › Models.")
                    .font(.eden(size: 13))
                    .foregroundStyle(EdenTheme.muted)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .environment(\.defaultMinListRowHeight, 44)
        .scrollContentBackground(.hidden)
    }
}

/// The model sheet's row for the account: "Claude account · Claude account 3 ›" (orange when
/// that account is past the stop).
struct ClaudeAccountLink: View {
    var claude: PhoneClaude
    var picking: String??
    var onPick: (String?) -> Void

    var body: some View {
        let value = AccountText.value(claude, picking: picking)
        NavigationLink {
            ClaudeAccountList(claude: claude, picking: picking, onPick: onPick)
                .navigationTitle("Claude account")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            // (The value under the title, as the models' notes are: beside it, "Automatic ·
            // Claude account 3" was cut to "Claude acc…", the one word that mattered.)
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude account").font(.eden(size: 16)).foregroundStyle(EdenTheme.ink)
                Text(value.stopped ? "\(value.words) · \(AccountText.pastStop)" : value.words)
                    .font(.eden(size: 13))
                    .foregroundStyle(value.stopped ? EdenTheme.needsInk : EdenTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .listRowInsets(SessionSettingsSheet.rowInsets)
        .accessibilityLabel("Claude account: \(value.stopped ? "\(value.words), \(AccountText.pastStop)" : value.words)")
        .accessibilityIdentifier("claude-account-link")
    }
}

/// Switch account (the held session's banner, the iPad's model list): the session's accounts in
/// a sheet of their own. A pick that frees the session closes it, so the chat shows its messages
/// going in.
struct ClaudeAccountSheet: View {
    let model: SessionModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let claude = model.view.claude {
                    ClaudeAccountList(claude: claude, picking: model.pickingAccount) { picked in
                        Task {
                            if await model.setAccount(picked), model.view.hold == nil { dismiss() }
                        }
                    }
                } else {
                    Text("This session doesn’t run on a Claude account.")
                        .font(.eden(size: 15))
                        .foregroundStyle(EdenTheme.muted)
                        .padding(24)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text("Claude account").font(SessionSettingsSheet.barFont(17, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                        Text("This session").font(SessionSettingsSheet.barFont(12)).foregroundStyle(EdenTheme.muted)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("accounts-done")
                }
            }
        }
    }
}
