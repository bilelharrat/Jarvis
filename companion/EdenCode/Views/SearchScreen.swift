import SwiftUI

/// Search over the iPhone's whole screen, from the list's field (the redesign's 2 A). This is
/// the first version, the home lane's part 1 (2026-11-11): the Mac's ⌘K search as the drawer
/// had it (SessionSearch, SearchResultsView), under the field and a close button. Part 2 builds
/// the screen out (recent sessions before typing, two rows a group with Show all, the typed
/// words marked); the list opens it with store.openSearch, and closes it with store.searching.
struct SearchScreen: View {
    @Environment(EdenCodeStore.self) private var store
    @FocusState private var typing: Bool
    @State private var dictation = Dictation()

    var body: some View {
        let search = store.search
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                DrawerSearchField(search: search, focus: $typing)
                Button { close() } label: {
                    Image(systemName: "xmark")
                        .font(.eden(size: 15, weight: .semibold))
                        .foregroundStyle(EdenTheme.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(PressScale(scale: 0.94))
                .gGlass(Circle(), interactive: true)
                .accessibilityLabel("Close search")
            }
            .padding(.horizontal, 16)
            .padding(.top, 5)
            .padding(.bottom, 8)
            if let project = search.project {
                SearchProjectChip(project: project, search: search)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            if let problem = dictation.problem {
                Text(problem).font(.eden(size: 12)).foregroundStyle(EdenTheme.failInk).padding(.horizontal, 20)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    StoreProblemBanner().padding(.horizontal, 2).padding(.bottom, 6)
                    if search.active {
                        SearchResultsView()
                    } else {
                        Text("Your sessions, their chats, and the files and code in your projects on your Mac.")
                            .font(.eden(size: 14))
                            .foregroundStyle(EdenTheme.muted)
                            .padding(12)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .background { EdenBackground() }
        .onAppear {
            typing = true
            Task {
                // (A field that came in with the screen can miss the first ask.)
                try? await Task.sleep(for: .milliseconds(250))
                if !typing { typing = true }
            }
            if store.searchListens { Task { await dictation.start() } }
        }
        .onDisappear { dictation.stop() }
        .onChange(of: dictation.heard) { _, heard in if !heard.isEmpty { search.text = heard } }
    }

    private func close() {
        dictation.stop()
        typing = false
        store.search.reset()
        store.searching = false
    }
}
