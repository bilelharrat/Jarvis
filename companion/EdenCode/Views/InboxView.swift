import SwiftUI

/// Needs attention (from the drawer): every card that waits on the owner in Eden Code, newest
/// last, each opening its session with the card in it (G4).
struct InboxView: View {
    @Environment(EdenCodeStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // (The Mac can't be had: said here too, and no "Nothing waits on you" it didn't say.)
                StoreProblemBanner()
                if store.home.attention.isEmpty {
                    if Self.saysNothingWaits(store) {
                        VStack(spacing: 8) {
                            Image(systemName: "checkmark.circle").font(.eden(size: 30)).foregroundStyle(EdenTheme.checkGreen)
                            Text("Nothing waits on you").font(.headline).foregroundStyle(EdenTheme.ink)
                            Text("Approvals and questions from your sessions show up here, and as notifications.")
                                .font(.subheadline).foregroundStyle(EdenTheme.muted).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(24).gGlass(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.home.attention.enumerated()), id: \.element.id) { index, card in
                            Button { store.show(card: card) } label: { CardRow(card: card, session: session(card)) }
                                .buttonStyle(.plain)
                            if index < store.home.attention.count - 1 { Divider().overlay(EdenTheme.divider).padding(.leading, 60) }
                        }
                    }
                    .gGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(EdenBackground())
        .navigationTitle("Inbox")
        .refreshable { await store.refreshHome() }
    }

    /// "Nothing waits on you" only when the Mac said so: not while it can't be reached.
    static func saysNothingWaits(_ store: EdenCodeStore) -> Bool {
        store.home.attention.isEmpty && store.issue == nil
    }

    private func session(_ card: PhoneCard) -> PhoneSummary? {
        store.home.sessions.first { $0.id == card.taskID }
    }

    /// "An approval and a question", "2 approvals".
    static func summary(_ cards: [PhoneCard]) -> String {
        let questions = cards.filter(\.approval.isQuestion).count
        let approvals = cards.count - questions
        func n(_ count: Int, _ word: String) -> String {
            count == 1 ? "\(word.first.map { "aeiou".contains($0) } == true ? "An" : "A") \(word)" : "\(count) \(word)s"
        }
        switch (approvals, questions) {
        case (0, 0): return "A session is waiting on you"
        case (_, 0): return n(approvals, "approval")
        case (0, _): return n(questions, "question")
        default: return "\(n(approvals, "approval")) and \(n(questions, "question").lowercased())"
        }
    }
}

struct CardRow: View {
    var card: PhoneCard
    var session: PhoneSummary?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: card.approval.isQuestion ? "questionmark.bubble.fill" : card.faceID ? "exclamationmark.triangle.fill" : "hand.raised.fill")
                // (Its tile stays 34 pt: the glyph stops at xxxLarge's size, inside it.)
                .font(.system(size: min(EdenType.scaled(16), EdenType.scaled(16, at: .extraExtraExtraLarge)), weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(card.approval.isQuestion ? EdenTheme.accentFill : EdenTheme.orangeFill, in: .rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 1) {
                Text(card.approval.question).font(.eden(size: 15, weight: .medium)).foregroundStyle(EdenTheme.ink)
                    // (At the accessibility sizes the question is whole: "Can I add the passke…" at AX5.)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                Text([session?.title, session?.project, card.macOnly ? "Answer on your Mac" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.eden(size: 13)).foregroundStyle(EdenTheme.muted).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.eden(size: 13, weight: .semibold)).foregroundStyle(EdenTheme.chevron)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(.rect)
    }
}
