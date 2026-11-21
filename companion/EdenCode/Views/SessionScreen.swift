import PhotosUI
import SwiftUI

/// One session, filling the screen (G1, GChat.dc.html): the soft wallpaper; three floating
/// glass controls (on the iPhone ‹ back to the list, with how many other sessions wait on the
/// owner, 01-home A-2; the title pill with the session's name and one coloured word,
/// "Working · askeden"; ✎ starts a new session); the owner's words in blue,
/// Eden's replies in frosted bubbles, steps in one glass panel of ✓ lines, "N files changed ›"
/// (the Changes screen), one live status line; the input box at the bottom. On the iPhone
/// (5 A, 4 A) it's PhoneComposer, its model label over it, and a card that waits sits right
/// on it, the box answering it in words; on the iPad, Eden chat's input bar, whose place a
/// card takes (G4, GAsk.dc.html) until answered, or until "Reply instead".
struct SessionScreen: View {
    let id: Int
    @Environment(EdenCodeStore.self) private var store
    @State private var model: SessionModel?
    /// What's typed in the input bar (only its field reads the text: a key doesn't draw this screen).
    /// Kept by the store, so a new text size (which builds every screen again) doesn't clear it.
    private var draft: ComposerDraft { store.draft("session:\(id)") }
    @State private var dictation = Dictation()
    @State private var pictures: [CodeAttachment] = []
    /// Videos and documents, uploading from the moment they're picked (BigFiles).
    @State private var files = BigFiles()
    /// A message waits for its files' uploads.
    @State private var waitingForFiles = false
    /// The words of the message that waits for its uploads (shown under the chips meanwhile).
    @State private var waitingWords: String?
    @State private var confirmCopy: String?
    /// Cards answered here, hidden before the Mac's next answer drops them.
    @State private var answered: Set<String> = []
    /// "Reply instead" (the iPad): the card whose question the input bar answers in words.
    @State private var replyingTo: String?
    /// The iPhone's model, effort and mode sheet (its input box's label), open.
    @State private var choosingSettings = false
    /// The held session's Switch account (and the iPad's model list's Claude account row).
    @State private var choosingAccount = false
    /// The owner has scrolled the transcript, and it's within a screen of its top: the older
    /// pages load then (readBack).
    @State private var scrolled = false
    @State private var nearTop = false
    @State private var position = ScrollPosition()
    @State private var keepPlace = KeepPlace()
    /// The reader is at the newest (the list's end in sight): new words and entries keep it
    /// there. Scrolled up to read, they arrive below and the screen stays where it is (it was
    /// pulled back to the bottom with every streamed word, 2026-11-11).
    @State private var following = true
    /// What the finger is doing to the list (only the reader's own scrolling moves `following`).
    @State private var scrollPhase: ScrollPhase = .idle
    /// The list's end is in sight now (within 60 pt).
    @State private var atEnd = true
    /// An older page that came while the list was moving: it goes in once the list is still.
    @State private var heldPage: PhoneView?
    /// This screen started the model's long poll (and stops it once, as it goes).
    @State private var watching = false
    /// The iPhone's turns whose work lines are open (the chat: ChatRows).
    @State private var folds = TurnFolds()
    /// A compact width (the iPhone) reads the session as a chat, each turn's work folded into
    /// one line (redesign item 3 A); the iPad's regular width keeps its rows as they are.
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var chat: Bool { sizeClass != .regular }
    /// At the accessibility sizes the title pill's words wrap instead of ending in "…".
    @Environment(\.dynamicTypeSize) private var typeSize
    private let speaker = Speaker.shared

    var body: some View {
        let _ = BodyCount.tick("SessionScreen")
        GeometryReader { geo in
            Group {
                if let model {
                    transcript(model, width: geo.size.width)
                } else {
                    Color.clear
                }
            }
            // The header and the input bar are bars over the transcript, not drawn on it: the
            // list starts below the header and ends above the input bar (and the keyboard,
            // any keyboard: the bar rides on it), and what scrolls under either goes softly
            // under a blur that reaches up behind the clock and the Dynamic Island (Apple's
            // scroll edge effect) instead of colliding with them. (Owner's TestFlight 2
            // screenshots: the first reply behind the title pill, a step over the clock, the
            // last lines behind the input bar.)
            .safeAreaBar(edge: .top, spacing: 0) {
                header
                    .padding(.top, 5)
                    .padding(.bottom, 6)
                    .movesForDrawer()
                    .background { GBarScrim(edge: .top) }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                bottom(room: geo.size.height)
                    .padding(.top, 6)
                    .movesForDrawer()
                    .background { GBarScrim(edge: .bottom) }
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
        .background { EdenBackground() }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            // The store keeps the last few sessions' models: one opened again carries on from
            // where it was (only what's new comes) instead of loading it all again.
            if model == nil, let kept = store.sessionModel(id) {
                model = kept
                #if DEBUG
                if let typed = EdenDebug.typed { draft.text = typed }
                #endif
            }
            if !watching, let model { watching = true; model.start() }
            #if DEBUG
            // -EDENCODEModels YES: the iPhone's model, effort and mode sheet open (screenshots).
            if EdenDebug.models && chat { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { choosingSettings = true } }
            #endif
        }
        .environment(\.attachFiles, files)
        .onDisappear {
            if watching { watching = false; model?.stopWatching() }
            dictation.stop()
        }
        .onChange(of: dictation.heard) { _, heard in
            if !heard.isEmpty { draft.text = heard }
        }
        .onChange(of: model?.entries.last?.i) { _, _ in
            guard store.speakReplies, let last = model?.entries.last, last.role == .assistant else { return }
            speaker.speak(last.text, id: "r\(last.i)")
        }
        .confirmationDialog(confirmCopy == "land" ? "Land this copy into its branch?" : "Discard this copy?",
                            isPresented: Binding(get: { confirmCopy != nil }, set: { if !$0 { confirmCopy = nil } }),
                            titleVisibility: .visible) {
            Button(confirmCopy == "land" ? "Land" : "Discard", role: confirmCopy == "land" ? nil : .destructive) {
                let action = confirmCopy
                Task { if action == "land" { await model?.land() } else { await model?.discard() } }
            }
        } message: {
            Text("Your Mac puts up its card; answer it here or there.")
        }
        .fullScreenCover(isPresented: Binding(get: { store.phoneTerminal == id }, set: { if !$0 { store.phoneTerminal = nil } })) {
            TerminalPane(sessionID: id, dismiss: { store.phoneTerminal = nil })
                .environment(store)
                .background(EdenBackground())
                .edenTextSize()
        }
        .sheet(isPresented: $choosingSettings) {
            if let model {
                SessionSettingsFor(model: model)
                    // (As 05-composer-a-2 draws it: the session's title still in sight above it,
                    // and its three groups whole on a 6.3" iPhone, Bypass included.)
                    .presentationDetents([.fraction(0.92), .large])
                    .presentationBackground(.regularMaterial)
                    .edenTextSize()
            }
        }
        .sheet(isPresented: $choosingAccount) {
            if let model {
                ClaudeAccountSheet(model: model)
                    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
                    .presentationBackground(.regularMaterial)
                    .edenTextSize()
            }
        }
    }

    // MARK: - The three glass controls

    private var header: some View {
        HStack(spacing: 10) {
            if !store.split {
                // (It reads the list itself: the screen's body never does, so the home poll and a
                // streamed word don't draw the whole session again.)
                SessionBackButton(id: id)
            }
            titlePill
                .frame(minWidth: store.split ? 180 : nil)
                .layoutPriority(1)
            if store.split {
                PaneButtons()
            } else {
                GCircleButton(glyph: PencilGlyph(), label: "New session") { store.startNew() }
            }
        }
        .padding(.horizontal, 16)
    }

    /// The summary from the session list until the session's own view comes.
    private var summary: PhoneSummary? { store.home.sessions.first { $0.id == id } }

    private var status: CodeStatus {
        if pendingCard != nil { return .needsYou }
        if let model, model.view.status != .unknown { return model.view.status }
        return summary?.status ?? .unknown
    }

    private var title: String { model.map(\.title) ?? summary?.title ?? "Session" }
    /// The title pill's word: "On hold" while the session's messages wait (and it isn't working
    /// or waiting on the owner).
    private var statusWord: String { onHold ? GStatus.heldWord : GStatus.word(status) }
    private var onHold: Bool {
        let held = model.map { $0.view.hold != nil } ?? summary?.held ?? false
        return held && status != .working && status != .needsYou
    }
    /// The pill's dot and words: a held session's in the needs-you ink, as the list's row has it
    /// (not the green of the "Done" it was before the hold).
    private var pillStatus: CodeStatus { onHold ? .needsYou : status }
    private var project: String {
        let project = model?.view.project ?? ""
        return project.isEmpty ? summary?.project ?? "" : project
    }

    private var titlePill: some View {
        Menu {
            if filesChanged > 0 || model?.latestReceipt != nil {
                Button { store.showChanges(id) } label: { Label("See the changes", systemImage: "plus.forwardslash.minus") }
            }
            if let last = model?.entries.last(where: { $0.role == .assistant }) {
                Button { speaker.toggle(last.text, id: "last") } label: {
                    Label(speaker.speaking == "last" ? "Stop reading" : "Read the last reply aloud", systemImage: "speaker.wave.2")
                }
            }
            if !store.split {
                // (The iPad has its Terminal pane; the iPhone opens the same shell full screen.)
                Button { Keyboard.dismiss(); store.phoneTerminal = id } label: { Label("Terminal", systemImage: "terminal") }
            }
            if model?.working ?? false {
                Button(role: .destructive) { Task { await model?.stop() } } label: { Label("Stop", systemImage: "stop.fill") }
            }
            if !store.split {
                Button { Keyboard.dismiss(); store.goHome() } label: { Label("Your sessions", systemImage: "list.bullet") }
            }
        } label: {
            // (At the accessibility sizes the words wrap, up to three lines each, rather than end
            // in "…": "Passkey sig…", "Needs your OK · as…" at AX3.)
            let big = typeSize.isAccessibilitySize
            VStack(spacing: 0) {
                Text(title)
                    .font(.eden(size: 15, weight: .semibold))
                    .foregroundStyle(EdenTheme.ink)
                    .lineLimit(big ? 3 : 1)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: big)
                    .frame(maxWidth: big ? nil : 200)
                HStack(spacing: 5) {
                    Circle().fill(EdenTheme.dot(pillStatus)).frame(width: 6, height: 6)
                    Text([statusWord, project].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.eden(size: 11))
                        .lineLimit(big ? 3 : 1)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: big)
                }
                .foregroundStyle(GStatus.ink(pillStatus))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, big ? 6 : 3)
            .frame(maxWidth: .infinity, minHeight: 44)
            .fixedSize(horizontal: false, vertical: big)
            .contentShape(.rect(cornerRadius: 22))
        }
        // (Its words' own height: at AX5 the pill was cut above and below its lines.)
        .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
        .modifier(TitlePillGlass(tall: typeSize.isAccessibilitySize))
        .accessibilityLabel("\(title). \(statusWord)\(project.isEmpty ? "" : ", \(project)")")
        .accessibilityHint("Session actions")
        .accessibilityIdentifier("session-title")
    }

    // MARK: - The transcript

    /// The rows are lazy: only those near the screen are made (a long session has thousands).
    /// They are their own Equatable view (TranscriptRows), so the screen drawn again for
    /// anything else (a status, the home list, a keystroke) leaves them alone, and the streamed
    /// words are their own view too (LiveReply). What follows the rows (the live reply, the
    /// status line, the bottom mark) is always made, so "to the bottom" lands exactly.
    private func transcript(_ model: SessionModel, width: CGFloat) -> some View {
        let inner = width - 40
        let chat = self.chat
        // (The chat spaces its rows itself, by the turn: ChatRow.top.)
        let spacing: CGFloat = chat ? 0 : pendingCard == nil ? 18 : 16
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) {
                    if store.issue == nil, let problem = model.problem {
                        ProblemBanner(text: problem).padding(.bottom, chat ? 18 : 0)
                    } else if chat {
                        // (The chat spaces its rows itself: the banner keeps its own space.)
                        if store.issue != nil || store.problem != nil { StoreProblemBanner().padding(.bottom, 18) }
                    } else {
                        StoreProblemBanner()
                    }
                    if model.olderBefore > 0 {
                        // More above, on the Mac: they come as the owner reads back to the top
                        // (readBack; the session opened on its newest entries).
                        Spinner(size: 14)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, chat ? 18 : 0)
                            .accessibilityLabel("Earlier messages load as you scroll up")
                    }
                    if !model.loaded && (chat ? model.chatRows.isEmpty : model.shownRows.isEmpty) && model.live.isEmpty && model.problem == nil {
                        // Its first answer is on the way (over the relay, a second or two): say
                        // so, rather than an empty screen.
                        HStack(spacing: 10) {
                            Spinner(size: 14)
                            Text("Opening the session…").font(.eden(size: 14)).foregroundStyle(EdenTheme.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Opening the session")
                    }
                    if chat {
                        chatTail(model, inner: inner)
                    } else {
                        rowsTail(model, inner: inner, spacing: spacing)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .movesForDrawer()
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // The newest stays in sight when the list's room changes (the keyboard up or down,
            // the input bar growing a line, a card taking its place), not only when it grows.
            // (A short one still starts at the top, under the header.)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            // (Scrolled up to read, or with a finger on it, a reply growing below moves nothing on
            // screen: anchored at the end, every streamed word pulled the list back under the finger.
            // A turn's steps opening grow below their line, which stays put: folds.holding.)
            .defaultScrollAnchor(following && !touching && !folds.holding ? .bottom : .top, for: .sizeChanges)
            .defaultScrollAnchor(.top, for: .alignment)
            .onChange(of: folds.holding) { _, holding in
                // (The steps open: the newest may be out of sight now, or still in it.)
                if !holding { following = atEnd }
            }
            // A new entry at the end: there, smoothly once the session has loaded (its first
            // answer just lands at the bottom; an older page coming in above moves nothing),
            // while the reader is at the newest or it's their own message.
            .onChange(of: model.entries.last?.i) { before, _ in
                if before == nil {
                    proxy.scrollTo("bottom", anchor: .bottom)
                } else if (following && !touching) || model.entries.last?.role == .user {
                    following = true
                    withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .background { LiveFollower(model: model, proxy: proxy, following: following && !touching) }
            .overlay(alignment: .bottomTrailing) {
                if !following {
                    ToNewest {
                        following = true
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                    .padding(.trailing, 16)
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.easeOut(duration: 0.2), value: following)
            // Reading back: an older page once the owner has scrolled to within a screen and a
            // half of the top (never by itself while the session opens). It comes in above
            // what's on screen, which stays where it is: the list moves down by just as much.
            .scrollPosition($position)
            .onScrollPhaseChange { old, now in
                scrollPhase = now
                // The reader let go (or their flick ended): the screen follows if they left it
                // at the end. (The first move away can come before the phase says a finger is on
                // it, so it isn't only decided as the list moves.)
                if Self.byHand(old), now == .idle || now == .decelerating { following = atEnd }
                if now == .interacting { scrolled = true; readBack() }
                if now == .idle { putOlderIn() }
            }
            // The reader's own scrolling (a finger, its fling) decides whether the screen
            // follows the newest: within a little of the end, it does. (A reply growing below
            // moves the end away for a moment on its own; that isn't the reader leaving it.)
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.containerSize.height - geo.contentInsets.bottom >= geo.contentSize.height - 60
            } action: { _, now in
                atEnd = now
                if touching, now != following { following = now }
            }
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top < geo.containerSize.height * 1.5
            } action: { _, near in
                nearTop = near
                readBack()
            }
            .onScrollGeometryChange(for: ListPlace.self) { geo in
                ListPlace(height: geo.contentSize.height, offset: geo.contentOffset.y)
            } action: { old, new in
                guard keepPlace.pending, new.height > old.height else { return }
                keepPlace.pending = false
                position.scrollTo(y: new.offset + new.height - old.height)
            }
            .onChange(of: pendingCard?.id) { _, _ in
                if following { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
            // A keyboard's height (Gboard's too) comes in one or more notes as it settles. (The
            // owner is about to write: the newest comes back into sight.)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                following = true
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    /// The iPhone's chat (redesign item 3 A): the turns, each one's work folded into its line
    /// (which is live while it runs, so there's no status line under them), its files chip and
    /// receipt under its reply; then the reply streaming in, the isolated copy and the plan.
    @ViewBuilder
    private func chatTail(_ model: SessionModel, inner: CGFloat) -> some View {
        let rows = model.chatKept
        if !rows.isEmpty {
            LazyVStack(alignment: .leading, spacing: 0) {
                ChatRows(rows: rows, inner: inner, session: id, folds: folds, model: model)
            }
        }
        // (Spaced as a reply in the chat: none under a work line, which keeps its own. Its glass's
        // rims grow for nothing: GlassRims.)
        LiveReply(model: model, inner: inner, top: SessionModel.spaceBeforeLiveReply(after: rows.last?.value.kind), layerRims: true)
        if !model.view.queue.isEmpty { waiting(model, inner: inner).padding(.top, 18) }
        if let copy = model.view.copy { copyBar(copy).padding(.top, 18) }
        if !model.view.todos.isEmpty { plan(model.view.todos).padding(.top, 18) }
    }

    /// The iPad's rows (and every width's before the chat): steps in their panel, "N files
    /// changed ›", the one live status line.
    @ViewBuilder
    private func rowsTail(_ model: SessionModel, inner: CGFloat, spacing: CGFloat) -> some View {
        if !model.shownRows.isEmpty {
            LazyVStack(alignment: .leading, spacing: spacing) {
                // (Not .equatable(): that wraps the rows into one view, which the
                // stack would then make whole. SwiftUI compares the rows itself.)
                TranscriptRows(rows: model.shownKept, inner: inner, filesChanged: filesChanged, session: id)
            }
        }
        LiveReply(model: model, inner: inner)
        if !model.view.queue.isEmpty { waiting(model, inner: inner) }
        if filesChanged > 0 {
            Button { if SwipeGuard.allowsTap() { store.showChanges(id) } } label: {
                HStack(spacing: 8) {
                    DiffGlyph().stroke(EdenTheme.ink, lineWidth: 1.6).frame(width: 16, height: 16)
                    Text("\(filesChanged) file\(filesChanged == 1 ? "" : "s") changed").font(.eden(size: 14)).foregroundStyle(EdenTheme.ink)
                    Text("›").font(.eden(size: 14)).foregroundStyle(EdenTheme.chevron)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(PressScale(scale: 0.97))
            .gGlass(RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
            .accessibilityLabel("\(filesChanged) files changed. See the changes")
        }
        if let copy = model.view.copy { copyBar(copy) }
        if !model.view.todos.isEmpty { plan(model.view.todos) }
        if model.working {
            HStack(spacing: 10) {
                Spinner(size: 14)
                Text(model.view.doing.isEmpty ? "Working" : model.view.doing.replacingOccurrences(of: "…", with: ""))
                    .font(.eden(size: 14))
                    .foregroundStyle(EdenTheme.muted)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(model.statusLine)
            .accessibilityAddTraits(.updatesFrequently)
        }
    }

    /// The messages that wait on the Mac for the session (sent while it works, or held): after
    /// the chat, as the Mac window's queue shows them, until the session takes them.
    private func waiting(_ model: SessionModel, inner: CGFloat) -> some View {
        WaitingMessages(queue: model.view.queue, queued: model.view.queued, held: model.view.hold != nil, inner: inner)
    }

    /// The page before the first entry held, while the owner reads near the top (and the next
    /// one if they're still there when it comes).
    private func readBack() {
        guard scrolled, nearTop, heldPage == nil, let model, model.olderBefore > 0, !model.loadingOlder else { return }
        Task {
            // (A failed page waits for the next scroll.)
            guard let page = await model.fetchOlder() else { return }
            heldPage = page
            putOlderIn()
        }
    }

    /// The older page goes in once the list is still. Put in while a flick still carried the
    /// list, the place it kept was lost to the flick, and the screen jumped a page further back
    /// (2026-11-11: from entry 377 to 259 when the page came within the flick).
    private func putOlderIn() {
        guard let page = heldPage, scrollPhase == .idle, let model else { return }
        heldPage = nil
        let held = model.entries.count
        model.takeOlder(page)
        if model.entries.count != held { keepPlace.pending = true }  // (before the next layout, which grows the list above)
    }

    /// The reader's finger (or its flick) is moving the list: nothing scrolls it for them then
    /// (a word streaming in pulled it back to the end under the finger, so it never left it).
    private var touching: Bool { Self.byHand(scrollPhase) }

    /// A phase in which the reader moves the list (not the screen scrolling itself).
    private static func byHand(_ phase: ScrollPhase) -> Bool {
        phase == .interacting || phase == .decelerating || phase == .tracking
    }

    /// The list's height and where it's scrolled to, to make up for a page added above.
    private struct ListPlace: Equatable {
        var height: CGFloat
        var offset: CGFloat
    }

    /// An older page is in and the list hasn't grown for it yet (not state: nothing redraws).
    private final class KeepPlace {
        var pending = false
    }

    private var filesChanged: Int {
        model?.latestReceipt?.fileCount ?? 0
    }

    private func copyBar(_ copy: PhoneView.Copy) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.branch").foregroundStyle(EdenTheme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Isolated copy").font(.eden(size: 14, weight: .semibold)).foregroundStyle(EdenTheme.ink)
                Text("\(copy.branch) → \(copy.into)").font(.eden(size: 12)).foregroundStyle(EdenTheme.muted).lineLimit(1)
            }
            Spacer()
            Button("Discard") { if SwipeGuard.allowsTap() { confirmCopy = "discard" } }.buttonStyle(.glass).disabled(copy.busy)
            Button("Land") { if SwipeGuard.allowsTap() { confirmCopy = "land" } }.buttonStyle(.glassProminent).tint(EdenTheme.accentFill).disabled(copy.busy)
        }
        .font(.eden(size: 13, weight: .semibold))
        .padding(12)
        .gGlass(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// The plan, folded or open as the owner left it in this session (PlanCard).
    private func plan(_ todos: [PhoneView.Todo]) -> some View {
        PlanCard(todos: todos, name: PlanFolds.name(mac: store.current.map(MacStore.key) ?? "", session: id), folds: folds)
    }

    // MARK: - The bottom: a card that waits, or the input bar

    /// The first card of this session's that waits on the owner.
    private var pendingCard: PhoneCard? {
        let cards = (model?.view.cards ?? []) + store.home.attention.filter { $0.taskID == id }
        return cards.first { !answered.contains($0.id) }
    }

    @ViewBuilder private func bottom(room: CGFloat) -> some View {
        if chat {
            phoneBottom(room: room)
        } else if let card = pendingCard, replyingTo != card.id {
            AskCard(card: card,
                    onReply: card.macOnly ? nil : { replyingTo = card.id },
                    onAnswered: { answered.insert(card.id) })
                .id(card.id)
                .padding(.horizontal, 12)
                .padding(.bottom, -4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
            composer(room: room)
        }
    }

    private var replyCard: PhoneCard? {
        guard let replyingTo, let card = pendingCard, card.id == replyingTo else { return nil }
        return card
    }

    /// The iPhone's bottom (the redesign's 4 A and 5 A): a card that waits sits right on the
    /// input box (8 pt apart), which stays and reads "Or say what to do instead…"; the box's
    /// model label comes back once the card is answered.
    private func phoneBottom(room: CGFloat) -> some View {
        let card = pendingCard
        return VStack(spacing: 8) {
            jobsBar(room: room)
            holdBanner
            if let card {
                // (At the largest text sizes the card's words scroll inside it past a share of
                // the screen, so the card, the box and some transcript all fit. 28 %: a usual
                // command shows whole under its line; at 24 % it sat one scroll below it.)
                Group {
                    if card.compact {
                        CompactAskCard(card: card, topMost: max(110, room * 0.28), onAnswered: { answered.insert(card.id) })
                    } else {
                        // (A question, a plan, one only the Mac may allow: the full card.)
                        AskCard(card: card, most: max(220, room * 0.5), onAnswered: { answered.insert(card.id) })
                    }
                }
                .id(card.id)
                .padding(.horizontal, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            notes
            PhoneComposer(
                draft: draft,
                working: model?.working ?? false,
                answering: card != nil,
                answerPrompt: card?.boxPrompt ?? "",
                label: model.map { ModelLabelText.session($0.view) } ?? ModelLabelText(model: "Model", effort: "", mode: ""),
                showsLabel: card == nil,
                dictating: dictation.listening,
                talking: speaker.speaking == "last",
                attachments: pictures.count + files.items.count,
                // (A swipe across the box, to open the drawer, presses none of them: SwipeGuard.)
                onSend: { if SwipeGuard.allowsTap() { submit(steer: false) } },
                onSteer: { if SwipeGuard.allowsTap() { submit(steer: true) } },
                onQueue: { if SwipeGuard.allowsTap() { submit(steer: false) } },
                onStop: { if SwipeGuard.allowsTap() { Task { await model?.stop() } } },
                onDictate: { Task { await dictation.toggle() } },
                onTalk: {
                    if let last = model?.entries.last(where: { $0.role == .assistant }) { speaker.toggle(last.text, id: "last") }
                },
                onSettings: { if SwipeGuard.allowsTap() { choosingSettings = true } },
                onPictures: pick,
                onFiles: pick
            )
            .padding(.horizontal, 4)
        }
        .padding(.bottom, -4)
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: card?.id)
        .animation(.easeOut(duration: 0.25), value: model?.view.hold)
    }

    /// While the session's messages wait: why, when it frees up, and Switch account.
    @ViewBuilder private var holdBanner: some View {
        if let model, let hold = model.view.hold {
            HoldBanner(hold: hold, claude: model.view.claude) {
                if SwipeGuard.allowsTap() { Keyboard.dismiss(); choosingAccount = true }
            }
            .padding(.horizontal, 12)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    /// The session's background jobs, on their line above the input bar.
    @ViewBuilder private func jobsBar(room: CGFloat) -> some View {
        if let model, !model.view.background.isEmpty {
            BackgroundJobsBar(session: id, mac: store.current.map(MacStore.key) ?? "", jobs: model.view.background,
                              stopping: model.stoppingJobs,
                              listMost: room / 4) { job in Task { await model.stopBackground(job) } }
                .equatable()
                .padding(.horizontal, 12)
                .transition(.opacity)
        }
    }

    /// What was said a moment ago (where a message went), dictation's problem, the pictures.
    @ViewBuilder private var notes: some View {
        if let said = model?.said {
            Text(said).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        if let problem = dictation.problem {
            Text(problem).font(.eden(size: 12)).foregroundStyle(EdenTheme.failInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        AttachmentChips(pictures: $pictures, files: files, waiting: waitingForFiles, message: waitingWords)
    }

    private func composer(room: CGFloat) -> some View {
        let view = model?.view
        return VStack(spacing: 6) {
            jobsBar(room: room)
            holdBanner
            if let card = replyCard {
                Button { replyingTo = nil } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrowshape.turn.up.left.fill").font(.eden(size: 11))
                        Text("Replying to: \(card.approval.question)").lineLimit(1)
                        Image(systemName: "xmark").font(.eden(size: 10, weight: .bold))
                    }
                    .font(.eden(size: 12, weight: .medium)).foregroundStyle(EdenTheme.ink2)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .gGlass(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Replying to \(card.approval.question). Back to the question")
            }
            if let said = model?.said {
                Text(said).font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
            }
            if let problem = dictation.problem {
                Text(problem).font(.eden(size: 12)).foregroundStyle(EdenTheme.failInk)
            }
            AttachmentChips(pictures: $pictures, files: files, waiting: waitingForFiles, message: waitingWords)
            EdenComposer(
                draft: draft,
                working: model?.working ?? false,
                modeID: view?.mode ?? "ask",
                modeLabel: view?.modeLabel ?? "Manual",
                modelLabel: view?.modelLabel ?? "",
                modelRef: view?.model ?? "",
                modes: CodeModes.forSession(store.options.modes),
                models: store.options.models,
                dictating: dictation.listening,
                talking: speaker.speaking == "last",
                attachments: pictures.count + files.items.count,
                // (A swipe across the bar, to open the drawer, presses none of them: SwipeGuard.)
                onSend: { if SwipeGuard.allowsTap() { submit(steer: false) } },
                onSteer: { if SwipeGuard.allowsTap() { submit(steer: true) } },
                onStop: { if SwipeGuard.allowsTap() { Task { await model?.stop() } } },
                onDictate: { Task { await dictation.toggle() } },
                onTalk: {
                    if let last = model?.entries.last(where: { $0.role == .assistant }) { speaker.toggle(last.text, id: "last") }
                },
                onMode: { mode in Task { await model?.setMode(mode) } },
                onModel: { chosen in Task { await model?.setModel(chosen) } },
                onPictures: pick,
                onFiles: pick,
                account: view?.claude.map { AccountText.value($0, picking: model?.pickingAccount) },
                onAccount: { choosingAccount = true }
            )
            .padding(.horizontal, 4)
        }
        .padding(.bottom, -4)
        .animation(.easeOut(duration: 0.25), value: model?.view.hold)
    }

    /// Picked in Photos: pictures inline, as before; videos upload from now (BigFiles).
    private func pick(_ items: [PhotosPickerItem]) {
        Task { pictures += await files.take(items, backend: store.backend) }
    }

    /// Picked in Files: each uploads from now.
    private func pick(_ urls: [URL]) {
        files.add(files: urls, room: BigFiles.most - pictures.count - files.items.count, backend: store.backend)
    }

    private func submit(steer: Bool) {
        // A message waits for its files: the next goes after it (the words stay in the box).
        if waitingForFiles && (chat ? pendingCard : replyCard) == nil {
            model?.note("Your message goes once its files are uploaded; send this one after it.")
            return
        }
        let message = draft.text
        let attached = pictures
        dictation.stop()
        draft.text = ""
        // A card waits: the words are its answer (the iPhone's box, under its card; the iPad's
        // after "Reply instead"): its no with what to do instead, a question's own words, a
        // plan's Keep planning with what to change. Pictures stay for the next message.
        if let card = chat ? pendingCard : replyCard, !message.trimmed.isEmpty {
            Task {
                if await store.answer(card, card.wordsChoice, feedback: message.trimmed) {
                    answered.insert(card.id)
                    replyingTo = nil
                } else {
                    draft.text = Self.putBack(message, into: draft.text)
                    model?.said = "Your Mac didn’t take that answer. Your words are back in the box."
                }
            }
            return
        }
        // Videos and documents upload from the moment they're picked: the message goes once
        // they're on the Mac, with their paths (they stay on the bar until it went).
        let chosen = files.claim()
        guard !message.trimmed.isEmpty || !attached.isEmpty || !chosen.isEmpty else { return }
        pictures = []
        following = true
        Task {
            var paths: [String] = []
            if !chosen.isEmpty {
                waitingForFiles = true
                waitingWords = message
                defer { waitingForFiles = false; waitingWords = nil }
                do {
                    paths = try await files.paths(of: chosen)
                } catch {
                    files.unclaim(chosen)
                    draft.text = Self.putBack(message, into: draft.text)
                    pictures = attached + pictures
                    files.problem = error.localizedDescription
                    return
                }
            }
            let sent = await model?.send(message, steer: steer, pictures: attached, files: paths) ?? false
            if sent {
                files.sent(chosen)
            } else {
                files.unclaim(chosen)
                draft.text = Self.putBack(message, into: draft.text)
                pictures = attached + pictures
            }
        }
    }

    /// A message that didn't go, back in the box, before anything typed since it was sent (a
    /// send can take a while to fail: what was typed meanwhile stays too).
    static func putBack(_ message: String, into typed: String) -> String {
        if typed.trimmed.isEmpty { return message }
        if message.trimmed.isEmpty { return typed }
        return message + "\n" + typed
    }

    /// Pictures from the photo picker as JPEGs the Mac's composer takes (at most 8 MB each).
    static func load(_ items: [PhotosPickerItem]) async -> [CodeAttachment] {
        var out: [CodeAttachment] = []
        for (index, item) in items.prefix(6).enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { continue }
            let scaled = image.preparingThumbnail(of: fitting(image.size, 2048)) ?? image
            guard let jpeg = scaled.jpegData(compressionQuality: 0.8), jpeg.count < 8_000_000 else { continue }
            out.append(CodeAttachment(name: "photo-\(index + 1).jpg", mediaType: "image/jpeg", data: jpeg, thumbnail: nil))
        }
        return out
    }

    private static func fitting(_ size: CGSize, _ most: CGFloat) -> CGSize {
        let scale = min(1, most / max(size.width, size.height))
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}

/// The transcript's rows, as a view of their own: Equatable on what they show (the model's
/// rows, the same array until the entries change), so the session screen drawn again for
/// anything else (a status, the home list, a keystroke, the drawer) skips them, and new or
/// changed rows are the only ones drawn again. Their actions go through the store, not
/// closures, which would never compare equal. Its rows are the lazy stack's own children.
struct TranscriptRows: View, Equatable {
    let rows: [Kept<SessionModel.Row>]
    let inner: CGFloat
    let filesChanged: Int
    let session: Int

    static func == (a: Self, b: Self) -> Bool {
        Kept.same(a.rows, b.rows) && a.inner == b.inner && a.filesChanged == b.filesChanged && a.session == b.session
    }

    var body: some View {
        let _ = BodyCount.tick("TranscriptRows")
        ForEach(rows) { row in
            KeptTranscriptRow(row: row, inner: inner, filesChanged: filesChanged, session: session)
                .id(row.id)
        }
    }
}

/// A row as the list holds it: its box (Kept) and plain values, all a word wide, so a row that
/// didn't change is the same in memory and isn't drawn again when the list is.
struct KeptTranscriptRow: View {
    let row: Kept<SessionModel.Row>
    let inner: CGFloat
    let filesChanged: Int
    let session: Int

    var body: some View {
        TranscriptRow(row: row.value, inner: inner, filesChanged: filesChanged, session: session)
    }
}

/// One row: the owner's bubble, a run of steps, a reply (Copy and Read aloud on a long
/// press), an artifact's card, a note.
struct TranscriptRow: View {
    let row: SessionModel.Row
    let inner: CGFloat
    let filesChanged: Int
    let session: Int
    @Environment(EdenCodeStore.self) private var store
    private let speaker = Speaker.shared

    var body: some View {
        let _ = BodyCount.tick("TranscriptRow")
        switch row {
        case .user(let entry):
            UserBubble(text: entry.text)
                .frame(maxWidth: inner * 0.78 + 28, alignment: .trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .steps(let steps):
            StepsPanel(steps: steps)
        case .reply(let entry):
            ReplyBubble(text: entry.text, typing: false)
                .frame(maxWidth: inner * 0.88 + 28, alignment: .leading)
                .contextMenu {
                    Button { UIPasteboard.general.string = entry.text } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Button { speaker.toggle(entry.text, id: "r\(entry.i)") } label: {
                        Label(speaker.speaking == "r\(entry.i)" ? "Stop reading" : "Read aloud", systemImage: "speaker.wave.2")
                    }
                    if filesChanged > 0 {
                        Button { store.showChanges(session) } label: { Label("See the changes", systemImage: "plus.forwardslash.minus") }
                    }
                }
        case .artifact(let entry):
            if let art = entry.artifact {
                ArtifactCard(artifact: art) { if SwipeGuard.allowsTap() { store.openArtifact(art, session: session) } }
                    .frame(maxWidth: 440, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .note(let entry):
            Text(entry.text)
                .font(.eden(size: 13))
                .foregroundStyle(EdenTheme.muted)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(EdenTheme.fill.opacity(0.6), in: .rect(cornerRadius: 14))
        }
    }
}

/// The reply streaming in now. It reads the streamed words itself, so each new word draws
/// only this bubble again, not the screen; and it reads their Markdown a paragraph at a time
/// (LiveMarkdown), so only the paragraph being written is read and laid out again.
struct LiveReply: View {
    let model: SessionModel
    let inner: CGFloat
    /// The space above it (the iPhone's chat: none under a work line, which keeps its own).
    var top: CGFloat = 0
    /// Its glass's rims drawn by Core Animation (the iPhone's chat: GlassRims), so a bubble that
    /// grows with every drawing doesn't draw them again each time. The iPad's, as it was.
    var layerRims = false
    @State private var markdown = LiveMarkdown()

    var body: some View {
        let _ = BodyCount.tick("LiveReply")
        if !model.live.isEmpty {
            LiveBubble(blocks: markdown.blocks(for: model.live), layerRims: layerRims)
                .frame(maxWidth: inner * 0.88 + 28, alignment: .leading)
                .padding(.top, top)
                .id("live")
        }
    }
}

/// The streaming reply's bubble: ReplyBubble's look, its paragraphs each a Text of their own
/// (those done are compared and left alone), the gap between them exactly the blank line a
/// single Text puts there, so the reply doesn't move when its finished entry takes its place.
struct LiveBubble: View {
    let blocks: [LiveMarkdown.Block]
    /// GGlass's rims drawn by Core Animation (GlassRims): they cost nothing to grow.
    var layerRims = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: LiveMarkdown.paragraphGap(fontSize: EdenType.scaled(16))) {
                ForEach(blocks) { block in
                    LiveParagraph(block: block).equatable()
                }
            }
            HStack(spacing: 4) {
                ForEach(0..<3) { _ in Circle().fill(EdenTheme.muted).frame(width: 5, height: 5) }
            }
            .accessibilityLabel("Writing")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .gGlass(RoundedRectangle(cornerRadius: 20, style: .continuous), pathShadow: true, layerRims: layerRims)
        .accessibilityElement(children: .combine)
    }
}

/// One paragraph of the streaming reply. Equatable on its words: a paragraph that's done is
/// the same from one update to the next, and isn't drawn or laid out again.
struct LiveParagraph: View, Equatable {
    let block: LiveMarkdown.Block

    static func == (a: Self, b: Self) -> Bool { a.block.id == b.block.id && a.block.source == b.block.source }

    var body: some View {
        Text(block.text)
            .font(.eden(size: 16))
            .lineSpacing(5)
            .foregroundStyle(EdenTheme.ink)
    }
}

/// The streaming reply's Markdown, a paragraph at a time. A Mac sends the whole reply so far
/// with every answer: build 11 read all of it again each time, and laid out one Text of all
/// of it (9–11 ms an answer on a long reply). Here the paragraphs that are done (a blank line
/// after them, outside a ``` block) are read once and kept, and only the last one, still being
/// written, is read again.
@MainActor
final class LiveMarkdown {
    struct Block: Identifiable, Equatable {
        /// Its place in the reply (the paragraphs before it don't change while it streams).
        var id: Int
        var source: Substring
        var text: AttributedString
        static func == (a: Block, b: Block) -> Bool { a.id == b.id && a.source == b.source }
    }

    /// Paragraphs read, by their words (let go once there are many).
    private var read: [String: AttributedString] = [:]
    /// Paragraphs read so far (the tests count them).
    private(set) var reads = 0

    func blocks(for text: String) -> [Block] {
        let parts = Self.paragraphs(text)
        var out: [Block] = []
        out.reserveCapacity(parts.count)
        for (index, part) in parts.enumerated() {
            let last = index == parts.count - 1
            if !last, let known = read[String(part)] {
                out.append(Block(id: index, source: part, text: known))
                continue
            }
            let made = Self.markdown(part)
            reads += 1
            if !last {
                if read.count > 400 { read.removeAll(keepingCapacity: true) }
                read[String(part)] = made
            }
            out.append(Block(id: index, source: part, text: made))
        }
        return out
    }

    /// The text cut at each blank line ("\n\n") that isn't inside a ``` block: the paragraphs,
    /// in order, without the "\n\n" between them (a third newline stays with the next one, as
    /// the blank lines a single Text would draw).
    nonisolated static func paragraphs(_ text: String) -> [Substring] {
        var out: [Substring] = []
        var start = text.startIndex
        var fenced = false
        var i = text.startIndex
        let utf8 = text.utf8
        var previous: UInt8 = 0
        var ticks = 0
        while i < text.endIndex {
            let byte = utf8[i]
            if byte == UInt8(ascii: "`") {
                ticks += 1
                if ticks == 3 { fenced.toggle(); ticks = 0 }
            } else {
                ticks = 0
            }
            if byte == UInt8(ascii: "\n"), previous == UInt8(ascii: "\n"), !fenced {
                let cut = utf8.index(before: i)  // the first of the two newlines
                out.append(text[start..<cut])
                start = utf8.index(after: i)
                previous = 0
                i = start
                continue
            }
            previous = byte
            i = utf8.index(after: i)
        }
        out.append(text[start..<text.endIndex])
        return out
    }

    /// The gap between two paragraphs that a single Text draws for the blank line between
    /// them, at this size: the blank line's height and the line spacing on both its sides.
    static func paragraphGap(fontSize: CGFloat) -> CGFloat {
        UIFont.systemFont(ofSize: fontSize).lineHeight + 2 * 5
    }

    nonisolated static func markdown(_ source: Substring) -> AttributedString {
        (try? AttributedString(markdown: String(source), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(String(source))
    }
}

/// Keeps the newest in sight while words stream in (outside the lazy list, so it hears every
/// word wherever the list is), while the reader is at the newest.
private struct LiveFollower: View {
    let model: SessionModel
    let proxy: ScrollViewProxy
    let following: Bool

    var body: some View {
        Color.clear
            .onChange(of: model.live) { _, _ in
                if following { proxy.scrollTo("bottom", anchor: .bottom) }
            }
    }
}

/// "↓": back to the newest, once the reader has scrolled up away from it.
struct ToNewest: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down")
                .font(.eden(size: 15, weight: .semibold))
                .foregroundStyle(EdenTheme.ink)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(PressScale(scale: 0.92))
        .gGlass(Circle(), interactive: true)
        .accessibilityLabel("Go to the newest")
    }
}

/// A reply's Markdown, read once per text rather than on every redraw (a long reply takes
/// milliseconds to read): the same reading Text(LocalizedStringKey) does, inline only, its
/// spaces and line breaks kept.
@MainActor
enum ReplyMarkdown {
    private static var read: [String: AttributedString] = [:]

    /// keep false: read but not kept (the streaming reply, whose words change with every
    /// answer: kept, each one would push out the replies that are done).
    static func text(_ source: String, keep: Bool = true) -> AttributedString {
        if let found = read[source] { return found }
        let made = (try? AttributedString(markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(source)
        guard keep else { return made }
        if read.count >= 400 { read.removeAll(keepingCapacity: true) }
        read[source] = made
        return made
    }
}

/// The owner's words: the mockup's blue bubble (88 % blue with a light sheen from the top,
/// 20 pt corners, a blue glow under it).
struct UserBubble: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.eden(size: 16))
            .lineSpacing(2.5)
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(EdenTheme.accentFill.opacity(0.88))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(LinearGradient(stops: [.init(color: .white.opacity(0.25), location: 0), .init(color: .white.opacity(0), location: 0.55)],
                                                 startPoint: .top, endPoint: .bottom))
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.45), location: 0), .init(color: .clear, location: 0.12)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
                    .shadow(color: EdenTheme.accentFill.opacity(0.25), radius: 8, y: 6)
            }
            .textSelection(.enabled)
            .accessibilityLabel("You: \(text)")
    }
}

/// Eden's reply in a frosted glass bubble (Copy and Read aloud on a long press).
struct ReplyBubble: View {
    var text: String
    var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ReplyMarkdown.text(text, keep: !typing))
                .font(.eden(size: 16))
                .lineSpacing(5)
                .foregroundStyle(EdenTheme.ink)
            if typing {
                HStack(spacing: 4) {
                    ForEach(0..<3) { _ in Circle().fill(EdenTheme.muted).frame(width: 5, height: 5) }
                }
                .accessibilityLabel("Writing")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .gGlass(RoundedRectangle(cornerRadius: 20, style: .continuous), pathShadow: true)
        .accessibilityElement(children: .combine)
    }
}

/// The steps in one glass panel of ✓ lines (✗ for one that failed).
struct StepsPanel: View {
    var steps: [PhoneEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(steps) { step in
                (Text(step.stepFailed ? "✗" : "✓").fontWeight(.semibold).foregroundStyle(step.stepFailed ? EdenTheme.failInk : EdenTheme.checkGreen)
                 + Text(" " + step.stepLine.replacingOccurrences(of: "…", with: "")).foregroundStyle(EdenTheme.ink2))
                    .font(.eden(size: 14))
                    .lineLimit(2)
                    .accessibilityLabel((step.stepFailed ? "Failed: " : "Done: ") + step.stepLine)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .gGlass(RoundedRectangle(cornerRadius: 16, style: .continuous), pathShadow: true)
    }
}

/// The session's title pill's glass: a capsule, or a rounded rectangle when its words wrap to
/// more lines (the accessibility sizes), where a capsule's ends would cut into them.
private struct TitlePillGlass: ViewModifier {
    let tall: Bool

    func body(content: Content) -> some View {
        if tall {
            content.gGlass(RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: true)
        } else {
            content.gGlass(Capsule(), interactive: true)
        }
    }
}
