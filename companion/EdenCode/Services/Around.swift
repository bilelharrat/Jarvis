import ActivityKit
import Foundation
import UIKit
import UserNotifications
import WidgetKit

/// Push notifications: registers with APNs and hands the token to every paired Mac (the
/// companion's /api/push/register, the same path the companion app uses; the Mac sends
/// needs-you, done, failed and the handoff with its own key, or through the account).
///
/// The permission is asked in context (App Review 4.5.4, and it's kinder): only once a real
/// Mac is paired, never at first launch on the pairing screen and never in the demo. The app
/// works the same without it; Settings shows whether it's on and opens iOS Settings if not.
@MainActor
final class PushRegistrar: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushRegistrar()
    weak var store: EdenCodeStore?
    private(set) var token: String?
    /// A notification tapped, or a Lock Screen card that opens the app, before the store was
    /// there (they launched the app): opened as soon as it is.
    private var pendingPush: [String: Any]?
    private var pendingSession: Int?

    /// The notification center's delegate and Eden Code's categories (Allow, Deny and Reply
    /// instead… on an ask, held down on the Lock Screen), from launch.
    func listen() {
        UNUserNotificationCenter.current().delegate = self
        EdenCodeNotifications.register()
    }

    /// Opens a session now, or once the store is there.
    func open(session: Int) {
        if let store { store.open(session: session) } else { pendingSession = session }
    }

    func start(store: EdenCodeStore) {
        self.store = store
        listen()
        if let push = pendingPush {
            pendingPush = nil
            store.open(push: push)
        } else if let session = pendingSession {
            store.open(session: session)
        }
        pendingSession = nil
        // Already paired (an update, a relaunch): register again, asking only if never asked.
        if !store.macs.isEmpty && !store.demo {
            requestPermissionIfNeeded()
            LockScreen.keepKeys()
        }
    }

    /// Asks the first time (once a Mac is paired); registers whenever it's allowed.
    func requestPermissionIfNeeded() {
        Task {
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            var allowed = status == .authorized || status == .provisional || status == .ephemeral
            if status == .notDetermined {
                allowed = (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
            }
            if allowed { UIApplication.shared.registerForRemoteNotifications() }
        }
    }

    /// Whether notifications are on, for Settings.
    static func allowed() async -> Bool? {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: true
        case .denied: false
        default: nil
        }
    }

    func registerAgain() {
        guard let token else { return }
        Task { await store?.registerPush(token: token) }
    }

    func didRegister(_ deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        token = hex
        Task { await store?.registerPush(token: hex) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await MainActor.run { Task { await self.store?.refreshHome() } }
        return [.banner, .list, .sound, .badge]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let sendable = info.reduce(into: [String: Any]()) { $0["\($1.key)"] = $1.value }
        nonisolated(unsafe) let payload = sendable
        let action = response.actionIdentifier
        let typed = (response as? UNTextInputNotificationResponse)?.userText
        // Allow (after Face ID: the action needs the phone unlocked), Deny or Reply instead…
        // on an ask: answered in the background, as the app's card would.
        if action != UNNotificationDefaultActionIdentifier, action != UNNotificationDismissActionIdentifier {
            await LockScreen.answer(action: action, text: typed, userInfo: payload)
            return
        }
        await MainActor.run { self.open(push: payload) }
    }

    /// A notification tapped: its session now, or once the store is there (the tap launched
    /// the app: the delegate is set before the store is).
    func open(push: [String: Any]) {
        if let store { store.open(push: push) } else { pendingPush = push }
    }
}

/// The Lock Screen and Dynamic Island for running sessions (the companion's Live Activity
/// attributes and plan, Activity/JarvisActivity.swift; the iPhone redesign's 7 B): started
/// while the app is in front, with the Mac's own state for each (GET /api/code/phone/live: the
/// step, time, to-dos, model and cost, the ask, the receipt, the owner's words in plain);
/// updated by the Mac's pushes through each activity's token (/api/live/register); ended when
/// the session's turn is over, with its receipt. The app's push-to-start token goes to the
/// Mac too, so it can start one for a session that asks while the app isn't open; one the
/// owner swipes away, one the app ends (Live Activities turned off in the app) or Live
/// Activities turned off is told to the Mac, which notifies then.
@MainActor
final class EdenLiveActivities {
    typealias Attributes = JarvisActivityAttributes
    typealias Content = Attributes.ContentState
    /// The app's one (the store's, and at launch the activities the Mac starts by push).
    static let shared = EdenLiveActivities()
    private var watched: Set<String> = []
    /// The push-to-start token's watch, for the Mac it was sent to.
    private var starting: (mac: URL, task: Task<Void, Never>)?
    /// What the Mac was last told about starts: on, or off (nil: nothing yet).
    private var startsOn: Bool?
    /// The watch on activities the Mac starts by push, for the Mac in use (its tokens go there).
    private var observing: (mac: URL, task: Task<Void, Never>)?
    /// The Mac those tokens go to now.
    var observingMac: URL? { observing?.mac }
    /// Tells the Mac one is over here ("<kind>:<id>"), or "start": no more starts by push
    /// (the tests listen instead).
    var unregister: @Sendable (JarvisAPI, String) async -> Void = { api, key in try? await api.unregisterLiveActivity(key) }

    /// At launch, even when iOS wakes the app in the background just after the Mac started
    /// an activity by push: its token goes to the Mac in use, so the Mac can keep it current
    /// and end it with its receipt.
    func listen(api: JarvisAPI?) {
        observeStarted(api: api)
    }

    /// Showing and current (not over, its last words on the Lock Screen for a while).
    static func isLive(_ activity: Activity<Attributes>) -> Bool {
        activity.activityState == .active || activity.activityState == .stale
    }

    func sync(_ sessions: [PhoneSummary], enabled: Bool, api: JarvisAPI?, backend: (any CodeBackend)?) async {
        let allowed = ActivityAuthorizationInfo().areActivitiesEnabled
        tellStarts(enabled && allowed, api: api)
        observeStarted(api: api)
        guard allowed else { return }
        let summaries = enabled ? sessions.map { CodeSessionSummary(id: $0.id, title: $0.title, project: $0.project, status: $0.status) } : []
        let now = Date()
        var existing: [String: Content] = [:]
        // Over and still showing their receipt: not planned again (ending one again would keep
        // its receipt up), only cleared when a new turn of the same session starts.
        var over: [String: [Activity<Attributes>]] = [:]
        for activity in Activity<Attributes>.activities {
            guard Self.isLive(activity) else {
                over[activity.attributes.key, default: []].append(activity)
                continue
            }
            // (a push's sealed words, opened: the same as the app's plain ones, so an activity the
            // Mac keeps current isn't updated again for nothing)
            var state = activity.content.state
            if state.words == nil, let words = state.ownWords() {
                state.words = words
                state.sealed = nil
            }
            existing[activity.attributes.key] = state
            // (one the Mac started by push while the app was closed: its token goes to the Mac)
            watch(activity, api: api)
        }
        var wanted = LiveActivityPlan.wanted(sessions: summaries, delegations: [], now: now)
        // The Mac's own state for each one shown or to show (an older Mac has none: then the
        // title and status as before).
        let ids = Set(wanted.compactMap { Int($0.itemID) } + existing.keys.compactMap(Self.session(of:)))
        let mac = ids.isEmpty ? [:] : ((try? await backend?.liveStates(ids: ids.sorted())) ?? [:])
        wanted = wanted.map { item in
            guard let found = mac[item.key], !found.ended else { return item }
            var item = item
            item.content = found.state
            return item
        }
        let changes = LiveActivityPlan.changes(wanted: wanted, existing: existing, managing: [.code], sessions: summaries, now: now,
                                               canStart: UIApplication.shared.applicationState == .active)
        for (key, last) in changes.end {
            // Over: its receipt when the Mac has one, for a while; else gone (at once when Live
            // Activities are turned off in the app, or the session isn't there any more).
            let receipt = mac[key].flatMap { $0.ended ? $0.state : nil }
            let final = enabled ? receipt ?? last : nil
            for activity in Activity<Attributes>.activities where activity.attributes.key == key && Self.isLive(activity) {
                await activity.end(final.map { ActivityContent(state: $0, staleDate: nil) },
                                   dismissalPolicy: final?.receipt != nil ? .after(now.addingTimeInterval(15 * 60)) : (final == nil ? .immediate : .default))
            }
        }
        for item in changes.update {
            for activity in Activity<Attributes>.activities where activity.attributes.key == item.key && Self.isLive(activity) {
                let content = Self.content(item.content, now: now)
                if item.content.needsYou && !activity.content.state.needsYou {
                    await activity.update(content, alertConfiguration: Self.askAlert(item.content))
                } else {
                    await activity.update(content)
                }
            }
        }
        for item in changes.start {
            // The last turn's receipt goes: this turn's card takes its place.
            for old in over[item.key] ?? [] { await old.end(nil, dismissalPolicy: .immediate) }
            let attributes = Attributes(kind: item.kind, itemID: item.itemID)
            if let activity = try? Activity.request(attributes: attributes, content: Self.content(item.content, now: now), pushType: .token) {
                watch(activity, api: api)
            }
        }
    }

    static func session(of key: String) -> Int? {
        key.hasPrefix("code:") ? Int(key.dropFirst(5)) : nil
    }

    /// An ask comes first in the Dynamic Island, a receipt last.
    static func content(_ state: Content, now: Date) -> ActivityContent<Content> {
        let relevance: Double = state.needsYou ? 100 : (state.receipt == nil ? 50 : 1)
        return ActivityContent(state: state, staleDate: now.addingTimeInterval(15 * 60), relevanceScore: relevance)
    }

    /// Lights the phone up and opens the island: a session now needs the owner.
    static func askAlert(_ state: Content) -> AlertConfiguration {
        let title = state.words?.title ?? ""
        return AlertConfiguration(title: "Eden Code needs your OK", body: "\(title.isEmpty ? state.title : title)", sound: .default)
    }

    /// Tells the Mac this app's push-to-start token while Live Activities are on here, and
    /// that they're off when they turn off (once).
    private func tellStarts(_ on: Bool, api: JarvisAPI?) {
        guard let api else { return }
        if on {
            if starting?.mac == api.baseURL { return }
            starting?.task.cancel()
            startsOn = true
            let (bundle, environment) = Self.app()
            starting = (api.baseURL, Task {
                for await data in Activity<Attributes>.pushToStartTokenUpdates {
                    try? await api.registerLiveActivity("start", token: PushToken.hex(data), environment: environment, bundleID: bundle)
                }
            })
        } else if startsOn != false {
            starting?.task.cancel()
            starting = nil
            startsOn = false
            let unregister = unregister
            Task { await unregister(api, "start") }
        }
    }

    /// Activities the Mac started by push (while the app wasn't open): their own tokens go to
    /// it, so it can keep them current and end them.
    /// Activities the Mac in use starts by push: another Mac in use, another watch (Mac B's
    /// activities never send their tokens to Mac A).
    private func observeStarted(api: JarvisAPI?) {
        guard let api, observing?.mac != api.baseURL else { return }
        observing?.task.cancel()
        observing = (api.baseURL, Task { [weak self] in
            for await activity in Activity<Attributes>.activityUpdates {
                guard !Task.isCancelled else { return }
                self?.watch(activity, api: api)
            }
        })
    }

    private func watch(_ activity: Activity<Attributes>, api: JarvisAPI?) {
        guard let api, !watched.contains(activity.id) else { return }
        watched.insert(activity.id)
        let key = activity.attributes.key
        let (bundle, environment) = Self.app()
        let unregister = unregister
        Task {
            for await data in activity.pushTokenUpdates {
                try? await api.registerLiveActivity(key, token: PushToken.hex(data), environment: environment, bundleID: bundle)
            }
        }
        Task {
            // Swiped away, or ended here (Live Activities turned off in the app, the turn over):
            // the Mac stops pushing to it and notifies about this session again.
            for await state in activity.activityStateUpdates where state == .dismissed || state == .ended {
                await unregister(api, key)
                break
            }
        }
    }

    private static func app() -> (bundle: String, environment: String) {
        (Bundle.main.bundleIdentifier ?? "com.askeden.jarvis.edencode", PushEnvironment.current)
    }
}

extension WidgetSnapshotStore {
    static func save(home: PhoneHome, mac: String) {
        let live = home.sessions.filter { $0.status.isLive }
        let snapshot = EdenWidgetSnapshot(
            mac: mac,
            needsYou: home.needsYouCount,
            working: home.sessions.filter { $0.status == .working }.count,
            items: (live + home.sessions.filter { !$0.status.isLive }).prefix(4).map {
                .init(id: $0.id, title: $0.title, project: $0.project, status: $0.status.rawValue)
            },
            at: Date()
        )
        // (Whatever it shows: the sessions, what needs the owner, the running count, the Mac.)
        guard snapshot.differs(from: load()) else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
        WidgetCenter.shared.reloadTimelines(ofKind: "EdenCodeStatus")
    }
}
