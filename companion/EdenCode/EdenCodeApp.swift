import SwiftUI
import UIKit

/// Eden Code for iPhone: its own App Store app, on the same companion API, pairing, pinned
/// TLS and relay as the Eden companion (companion/Shared, iOS/Account's relay), with Eden
/// Code's own screens (docs/eden-code-phone.md).
@main
struct EdenCodeApp: App {
    @UIApplicationDelegateAdaptor(EdenCodeAppDelegate.self) private var delegate
    @State private var store: EdenCodeStore
    @Environment(\.scenePhase) private var phase

    init() {
        // Every call to the Mac, and the iPad's Mac window, goes straight to its address while
        // that answers, else through the encrypted relay (as the companion does, iOS/AppModel):
        // set before the store's first request. Machines paired through the relay go there at once.
        MacRoute.router = MacRouter.shared
        MacRouter.relayOnlySource = { MacStore.isRelayOnly($0) }
        // The Lock Screen's Allow, Deny and Stop run here (the app may be woken just for one).
        LockScreen.install()
        _store = State(initialValue: EdenCodeStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .onOpenURL { store.open(url: $0) }
                .onAppear {
                    PushRegistrar.shared.start(store: store)
                    #if DEBUG
                    EdenDebugOpen.apply(store)
                    Task { await LockScreenDemo.notify() }
                    #endif
                }
                .onChange(of: phase) { _, phase in
                    // (The Keychain couldn't be read at launch, before the first unlock: the
                    // Macs are read again now.)
                    if phase == .active { store.reloadMacsIfUnread() }
                    if phase == .active { store.startPolling() } else { store.stopPolling() }
                    // Signed in or out of the Eden account (in the Eden app) meanwhile: the
                    // relay is on or off for it.
                    if phase == .active { Task { await MacRouter.shared.reload() } }
                }
                #if DEBUG
                .preferredColorScheme(EdenDebug.dark ? .dark : nil)
                #endif
        }
    }
}

final class EdenCodeAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if DEBUG
        if EdenDebug.reset { MacStore.save([]) }
        // (The demo's screenshots and UI tests start from the same screen each time.)
        if EdenDebug.fixtures { UserDefaults.standard.removeObject(forKey: BackgroundJobsMemory.key) }
        #endif
        // Before launching ends (Apple's rule): a notification's Allow, Deny or Reply instead…
        // can wake the app in the background, with no screen, and is answered here.
        MainActor.assumeIsolated { PushRegistrar.shared.listen() }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushRegistrar.shared.didRegister(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}

    /// A Mac's quiet push about its sleep (going to sleep, or awake again): the foot line and
    /// the wake card change with it, and "Tell me when it's back" is told (MacSleepNotes).
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        guard let notice = MacSleepNotes.notice(userInfo) else { return completionHandler(.noData) }
        MainActor.assumeIsolated {
            if let store = PushRegistrar.shared.store {
                store.heard(sleepNotice: userInfo)
            } else {
                MacSleepNotes.heardAlone(notice, macs: MacStore.load())  // (woken in the background: no screen yet)
            }
        }
        completionHandler(.newData)
    }
}

#if DEBUG
/// -EDENCODEOpen: the screen to show at launch (for screenshots).
enum EdenDebugOpen {
    @MainActor static func apply(_ store: EdenCodeStore) {
        if let project = EdenDebug.searchProject { store.search.choose(project: project) }
        if let words = EdenDebug.search { store.search.text = words }
        guard let open = EdenDebug.open else { return }
        let parts = open.split(separator: ":").map(String.init)
        let id = parts.count > 1 ? Int(parts[1]) ?? 5 : 5
        switch parts.first {
        case "session": store.open(session: id)
        case "changes": store.openChanges(id)
        case "approve": if let card = store.home.attention.first { store.show(card: card) }
        case "drawer", "home":  // (the iPhone's drawer became its list of sessions, 2026-11-11)
            store.goHome()
        case "search":  // the search over the list (with -EDENCODESearch words)
            store.openSearch()
        case "newtask":  // the list's new-session bar with the keyboard (-EDENCODETyped words): NewTaskBar
            store.goHome()
        case "inbox": store.show(.inbox)
        case "queue": store.show(.queue)
        case "settings": store.show(.settings)
        case "usage": store.show(.usage)
        case "new": store.startNew()
        case "pair": store.showPairing = true
        case "terminal", "terminal-locked":  // terminal:<session>: the iPhone's terminal (unlocked: no Face ID in the simulator)
            store.open(session: id)
            if parts.first == "terminal" { store.terminalUnlocked.insert(id) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.phoneTerminal = id }
        case "pane":  // pane:<session>:<changes|files|git|commands> (the iPad)
            store.open(session: id)
            store.pane = parts.count > 2 ? EdenCodeStore.Pane(rawValue: parts[2]) : .files
            if store.pane == .terminal { store.terminalUnlocked.insert(id) }  // (screenshots: no Face ID in the simulator)
            if store.pane == .artifact {
                store.openArtifact(PhoneEntry.Artifact(aid: "demo", version: 1, title: "Checkout mockup", kind: "html"), session: id)
            }
        default: break
        }
    }
}
#endif
