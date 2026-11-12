import PhotosUI
import SwiftUI

/// The home's new-session bar (the redesign's 9 B, the owner's pick, 2026-11-11): there is no
/// new-session screen; a task is typed at the bottom of the list, in an input box like a
/// session's. Above it, the project chip (the one used last; its menu has the three used last
/// with their branch and what's running, All projects… and the isolated copy) and the model
/// label ("Opus 5.5 · Medium ›": the model, effort and mode). Start makes the session, which
/// shows up at the top of Working; the box empties and the chip keeps its project, so the
/// next task can follow at once. With the box empty and the keyboard up, today's three
/// starters sit under it as chips. The Mac's line is at the foot while the keyboard is down;
/// while the Mac sleeps, the wake card takes the bar's place (8 A).
/// A key typed draws the field alone (ComposerDraft), never the bar or the list.
struct NewTaskBar: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft = ComposerDraft()
    @State private var dictation = Dictation()
    @State private var pictures: [CodeAttachment] = []
    @State private var picked: [PhotosPickerItem] = []
    @State private var choosingSettings = false
    @State private var choosingProject = false
    @FocusState private var focused: Bool

    private var dark: Bool { scheme == .dark }

    var body: some View {
        let _ = BodyCount.tick("NewTaskBar")
        let task = store.newTask
        VStack(spacing: 0) {
            if let problem = task.problem ?? dictation.problem {
                Text(problem)
                    .font(.eden(size: 12))
                    .foregroundStyle(EdenTheme.failInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }
            if !pictures.isEmpty {
                HStack(spacing: 6) {
                    Label("\(pictures.count) picture\(pictures.count == 1 ? "" : "s")", systemImage: "photo")
                    Button { pictures = [] } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44).contentShape(.rect)
                    }
                    // (a 44 pt target in the 30 pt capsule)
                    .padding(.vertical, -7)
                    .accessibilityLabel("Remove pictures")
                }
                .font(.eden(size: 12, weight: .medium)).foregroundStyle(EdenTheme.ink2)
                .padding(.leading, 10)
                .gGlass(Capsule())
                .padding(.bottom, 6)
            }
            if store.link == .asleep {
                // While the Mac sleeps no session can start: the wake card takes the bar's
                // place (8 A). (The bar stays this view, so a task typed before is kept.)
                WakeCard()
                    .padding(.bottom, 4)
            } else {
                above
                    .padding(.leading, 4)
                    .padding(.trailing, 2)
                    .padding(.bottom, 6)
                box
                if focused && draft.blank {
                    starters.padding(.top, 8)
                }
            }
            if focused || typeSize.isAccessibilitySize {
                // (At the largest text sizes the Mac's line ends the list instead: HomeList.)
                Color.clear.frame(height: 8)
            } else {
                // (In the band between the box and the home indicator, as 01-home draws it;
                // its 44 pt target reaches under the box, which stays on top.)
                MacLine()
                    .padding(.vertical, -10)
                    .frame(height: 24)
                    .zIndex(-1)
            }
        }
        .padding(.horizontal, 12)
        .animation(.easeOut(duration: 0.2), value: focused)
        .animation(.easeOut(duration: 0.2), value: draft.blank)
        .onAppear(perform: pickProject)
        .onChange(of: store.options.projects) { _, _ in pickProject() }
        .onChange(of: store.newTaskFocus) { _, _ in
            // (Asked from a session: the list comes back first, then the field can take it.)
            focused = true
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                if !focused { focused = true }
            }
        }
        .onChange(of: dictation.heard) { _, heard in if !heard.isEmpty { draft.text = heard } }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task { pictures += await SessionScreen.load(items) }
        }
        .task { if store.options.projects.isEmpty { await store.refreshAll() } }
        .sheet(isPresented: $choosingSettings) {
            NewTaskSettingsSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $choosingProject) {
            AllProjectsSheet()
                .presentationDetents([.large])
        }
        #if DEBUG
        .onAppear {
            // -EDENCODEOpen newtask (-EDENCODETyped words): the bar with the keyboard, for screenshots.
            if EdenDebug.open == "newtask" {
                if let typed = EdenDebug.typed { draft.text = typed }
                focused = true
            }
        }
        #endif
    }

    private func pickProject() {
        store.newTask.pickProject(store.home.projectsByUse(store.options.projects))
    }

    // MARK: - The project chip and the model label

    /// (At the largest text sizes the two go one above the other, rather than cut short.)
    @ViewBuilder private var above: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 10) {
                ProjectChip(choosingProject: $choosingProject)
                ModelLabelButton { choosingSettings = true }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                ProjectChip(choosingProject: $choosingProject)
                ModelLabelButton { choosingSettings = true }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - The box: + · the task · the mic · Start

    private var box: some View {
        HStack(alignment: .bottom, spacing: 8) {
            PhotosPicker(selection: $picked, maxSelectionCount: 6, matching: .images) {
                Image(systemName: "plus")
                    .font(.eden(size: 15, weight: .medium))
                    .foregroundStyle(ComposerInk.ink(dark))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(ComposerInk.ink(dark).opacity(0.07)))
                    .overlay(Circle().strokeBorder(ComposerInk.ink(dark).opacity(0.10), lineWidth: 0.5))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .padding(-7)
            .padding(.bottom, 1)
            .accessibilityLabel(pictures.isEmpty ? "Add pictures" : "Add pictures, \(pictures.count) added")
            NewTaskField(draft: draft, focus: $focused, dark: dark)
            Button { Task { await dictation.toggle() } } label: {
                Image(systemName: "mic")
                    .font(.eden(size: 15, weight: .medium))
                    .foregroundStyle(dictation.listening ? ComposerInk.accent(dark) : ComposerInk.ink(dark))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(dictation.listening ? ComposerInk.accent(dark).opacity(0.13) : .clear))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(PressScale(scale: 0.94))
            .padding(-7)
            .padding(.bottom, 1)
            .accessibilityLabel(dictation.listening ? "Stop dictating" : "Dictate")
            if !draft.blank || !pictures.isEmpty {
                startButton
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .padding(EdgeInsets(top: 9, leading: 10, bottom: 9, trailing: 10))
        .background(fill)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(rim)
        .background(ring)
        .shadow(color: .black.opacity(dark ? 0.6 : 0.14), radius: dark ? 11 : 8, y: dark ? 14 : 10)
        .animation(.easeOut(duration: 0.15), value: draft.blank)
    }

    private var startButton: some View {
        let starting = store.newTask.starting
        return Button { start() } label: {
            ZStack {
                Text("Start").opacity(starting ? 0 : 1)
                if starting { ProgressView().tint(.white) }
            }
            .font(.eden(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.vertical, typeSize.isAccessibilitySize ? 6 : 0)
            .frame(minHeight: 32)
            .background(Capsule().fill(ComposerInk.accent(dark)))
            .overlay(Capsule().strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0), .init(color: .clear, location: 0.12)],
                                                           startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: ComposerInk.accent(dark).opacity(0.3), radius: 1, y: 1)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressScale(scale: 0.95))
        .padding(.vertical, -6)
        .padding(.leading, 2)
        .padding(.bottom, 1)
        .disabled(starting)
        .accessibilityLabel(starting ? "Starting" : "Start")
        .accessibilityHint("Starts a session with this task")
    }

    // MARK: - The starters

    /// Today's three (the owner kept them, 2026-11-11): under the empty box while it has the
    /// keyboard. A tap puts its words in the box.
    private var starters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(NewSessionScreen.starters, id: \.title) { starter in
                    Button { draft.text = starter.prompt } label: {
                        Text(starter.title)
                            .font(.eden(size: 14, weight: .semibold))
                            .foregroundStyle(EdenTheme.ink)
                            .padding(.horizontal, 14)
                            .padding(.vertical, typeSize.isAccessibilitySize ? 6 : 0)
                            .frame(minHeight: 34)
                            .gGlass(Capsule(), interactive: true)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(PressScale(scale: 0.96))
                    .accessibilityLabel("\(starter.title). \(starter.subtitle)")
                    .accessibilityHint("Puts its words in the task")
                }
            }
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    // MARK: - Start

    private func start() {
        guard !store.newTask.starting else { return }
        let prompt = draft.text
        let attached = pictures
        dictation.stop()
        Task {
            guard let id = await store.newTask.start(prompt, pictures: attached, store: store) else { return }
            if draft.text == prompt { draft.text = "" }
            pictures = []
            focused = false
            // Lit for a moment at the top of Working, then as the others.
            try? await Task.sleep(for: .seconds(4))
            if store.freshSession == id {
                withAnimation(.easeOut(duration: 0.6)) { store.freshSession = nil }
            }
        }
    }

    // MARK: - Glass (the session's input bar's)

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

/// The task's field, a view of its own: the only one that reads what's typed.
private struct NewTaskField: View {
    let draft: ComposerDraft
    var focus: FocusState<Bool>.Binding
    var dark: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let _ = BodyCount.tick("NewTaskField")
        @Bindable var draft = draft
        // At the largest text sizes the field's own prompt stays on one line, cut short
        // ("Describe a ne…"): there it's drawn behind the field instead, wrapping. (Only there
        // does this view read the text; elsewhere a key redraws the field alone.)
        let wraps = typeSize.isAccessibilitySize
        ZStack(alignment: .topLeading) {
            if wraps && draft.text.isEmpty {
                Self.prompt(dark)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
            }
            TextField("", text: $draft.text, prompt: wraps ? nil : Self.prompt(dark), axis: .vertical)
                .font(.eden(size: 16))
                .foregroundStyle(ComposerInk.ink(dark))
                .tint(ComposerInk.accent(dark))
                .lineLimit(1...6)
                .padding(.vertical, 5)
                .frame(minHeight: 34)
                .focused(focus)
                .accessibilityLabel("New task")
                // (What VoiceOver reads of the prompt, where it's drawn apart from the field.)
                .accessibilityHint(wraps ? "Describe a new task" : "")
        }
        .modifier(TapFocuses(on: wraps, focus: focus))
    }

    /// (The wrapped prompt reaches below the empty field's one line: a tap there takes the
    /// keyboard too. Elsewhere the field has all the taps to itself.)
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

    static func prompt(_ dark: Bool) -> Text {
        Text("Describe a new task…").font(.eden(size: 14.5)).foregroundStyle(ComposerInk.subtle(dark))
    }
}

// MARK: - The project chip

/// The project a new session starts in, as a chip (the one used last), and its menu: the
/// three used last with their branch and what's running, All projects… (a searchable list)
/// and the isolated copy. The keyboard stays up while it's open.
struct ProjectChip: View {
    @Binding var choosingProject: Bool
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        @Bindable var task = store.newTask
        let projects = store.home.projectsByUse(store.options.projects)
        Menu {
            // Each a toggle, ticked when it's the chip's: a menu item's second Text is its second
            // line ("main · 2 working"), which an inline picker's options dropped (09-new-session-b-2).
            Section("Recent") {
                ForEach(projects.prefix(3)) { item in
                    Toggle(isOn: Binding(get: { task.project == item.project.name },
                                         set: { if $0 { task.project = item.project.name } })) {
                        Text(item.project.name)
                        Text(ProjectChip.subtitle(item))
                    }
                }
            }
            Section {
                Button { choosingProject = true } label: { Label("All projects…", systemImage: "magnifyingglass") }
                Toggle(isOn: $task.isolated) { Label("Work in an isolated copy", systemImage: "arrow.triangle.branch") }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder")
                    .font(.eden(size: 13, weight: .medium))
                    .foregroundStyle(EdenTheme.accent)
                Text(task.project.isEmpty ? "Choose a project" : task.project)
                    .font(.eden(size: 13, weight: .semibold))
                    .foregroundStyle(EdenTheme.ink)
                    // (At the accessibility sizes the chip has its own line: a long name wraps
                    // there instead of losing its end.)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                if task.isolated {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.eden(size: 11, weight: .semibold))
                        .foregroundStyle(EdenTheme.accent)
                }
                Image(systemName: "chevron.down")
                    .font(.eden(size: 9, weight: .bold))
                    .foregroundStyle(EdenTheme.ink2)
            }
            .padding(.leading, 9)
            .padding(.trailing, 10)
            .padding(.vertical, 4)
            .frame(minHeight: 30)
            .background(Capsule().fill(EdenTheme.accent.opacity(0.11)))
            .overlay(Capsule().strokeBorder(EdenTheme.accent.opacity(0.3), lineWidth: 0.5))
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .padding(.vertical, -7)
        // (Recent first even when the menu opens upward, over the chip, as the mockup has it:
        // iOS turns an upward menu's items round otherwise.)
        .menuOrder(.fixed)
        .accessibilityLabel("Project: \(task.project.isEmpty ? "none" : task.project)\(task.isolated ? ", in an isolated copy" : ""). Change")
    }

    /// "main · 2 working", "redesign · 25 min ago": its branch, and what runs in it now or
    /// when it was used last.
    static func subtitle(_ item: PhoneHome.RecentProject, now: Date = Date()) -> String {
        var parts: [String] = []
        if !item.project.branch.isEmpty { parts.append(item.project.branch) }
        if item.working > 0 {
            parts.append("\(item.working) working")
        } else if item.usedAt != nil {
            parts.append(HomeTime.ago(item.usedAt, now: now))
        }
        return parts.joined(separator: " · ")
    }
}

/// "Opus 5.5 · Medium ›": the model a new session starts on and its effort; a tap opens the
/// three (model, effort, mode).
struct ModelLabelButton: View {
    var action: () -> Void
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let dark = scheme == .dark
        let label = store.newTask.label(store.options)
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label.model).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                if !label.effort.isEmpty {
                    Text("·").fontWeight(.regular).foregroundStyle(ComposerInk.subtle(dark)).padding(.horizontal, -1)
                    Text(label.effort).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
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
        .accessibilityLabel("Model, effort and mode: \(label.model)\(label.effort.isEmpty ? "" : ", \(label.effort) effort")")
    }
}

// MARK: - The sheets

/// The model, effort and mode a new session starts with (the model label's). The session's
/// own sheet (the input box's, 05-composer) is the same three.
struct NewTaskSettingsSheet: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var task = store.newTask
        let options = store.options
        let ref = task.modelRef(options)
        NavigationStack {
            List {
                Section("Model") {
                    if options.models.isEmpty {
                        Text("Your Mac hasn’t sent its models yet.").foregroundStyle(EdenTheme.muted)
                    }
                    ForEach(ModelMenu.sections(options.models)) { section in
                        ForEach(section.models) { model in
                            choice(model.name, note: model.needsKey ? (model.note.isEmpty ? "Needs a key on your Mac" : model.note) : model.note,
                                   chosen: model.ref == ref) { task.modelRef = model.ref }
                                .disabled(model.needsKey)
                                .opacity(model.needsKey ? 0.45 : 1)
                        }
                    }
                }
                if !options.efforts.isEmpty {
                    Section {
                        Picker("Effort", selection: Binding(get: { task.effort(options) }, set: { task.effort = $0 })) {
                            ForEach(options.efforts, id: \.self) { Text(CodeEfforts.name($0)).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    } header: {
                        Text("Effort")
                    } footer: {
                        Text("Higher thinks harder, and costs more.")
                    }
                }
                Section("Mode") {
                    ForEach(CodeModes.phone) { mode in
                        choice(mode.name, note: Self.note(mode.id), symbol: CodeModes.symbol(mode.id), chosen: task.mode(options) == mode.id) {
                            task.mode = mode.id
                        }
                    }
                }
            }
            .navigationTitle("New session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func choice(_ title: String, note: String, symbol: String? = nil, chosen: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: symbol).foregroundStyle(EdenTheme.accent).frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(EdenTheme.ink)
                    if !note.isEmpty { Text(note).font(.eden(size: 13)).foregroundStyle(EdenTheme.muted) }
                }
                Spacer(minLength: 8)
                if chosen {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(EdenTheme.accent)
                }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
    }

    static func note(_ mode: String) -> String {
        switch mode {
        case "ask": "Asks before each edit and command"
        case "edits": "Edits without asking. Commands still ask."
        default: ""
        }
    }
}

/// All projects… from the chip: every project on the Mac, the ones used last first, with a
/// search. A tap picks it and closes.
struct AllProjectsSheet: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    /// "main · 2 working" (what runs in blue, as 9 A draws it), "redesign · 25 min ago".
    private func subtitle(_ item: PhoneHome.RecentProject) -> Text {
        let branch = item.project.branch
        let rest = item.working > 0 ? "\(item.working) working" : (item.usedAt != nil ? HomeTime.ago(item.usedAt) : "")
        let joint = branch.isEmpty || rest.isEmpty ? "" : " · "
        return Text("\(Text(branch + joint).foregroundStyle(EdenTheme.muted))\(Text(rest).foregroundStyle(item.working > 0 ? EdenTheme.accent : EdenTheme.muted))")
            .font(.eden(size: 13))
    }

    var body: some View {
        let all = store.home.projectsByUse(store.options.projects)
        let words = query.trimmed.lowercased()
        let shown = words.isEmpty ? all : all.filter { $0.project.name.lowercased().contains(words) || $0.project.branch.lowercased().contains(words) }
        NavigationStack {
            List {
                ForEach(shown) { item in
                    Button {
                        store.newTask.project = item.project.name
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "folder").foregroundStyle(EdenTheme.accent).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.project.name).foregroundStyle(EdenTheme.ink)
                                if !ProjectChip.subtitle(item).isEmpty { subtitle(item) }
                            }
                            Spacer(minLength: 8)
                            if item.project.name == store.newTask.project {
                                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(EdenTheme.accent)
                            }
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                if shown.isEmpty {
                    Text(all.isEmpty ? "Your Mac hasn’t sent its projects yet." : "No project matches.")
                        .foregroundStyle(EdenTheme.muted)
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search projects")
            .navigationTitle("Projects")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}
