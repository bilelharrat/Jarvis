import ActivityKit
import Foundation
import Security
import UIKit
import UserNotifications

/// Answering a session from the Lock Screen (the iPhone redesign's 4 A and 7 B, 2026-11-11):
/// the Live Activity's Allow, Deny and Stop (EdenCodeCommon/LiveActivityIntents.swift, run here
/// in the app's process), and, where no Live Activity shows the ask, its notification's
/// Allow, Deny and Reply instead…. Each answer goes to the Mac as the app's card sends it
/// (/api/code/phone/answer), and the activity changes at once.
///
/// Allow needs the phone unlocked: iOS asks for Face ID or the passcode before the intent or
/// the notification action runs (authenticationPolicy, .authenticationRequired), and the app
/// checks the phone really is unlocked before it answers (DeviceLock); when it isn't, Allow
/// opens the app on the session instead, where Allow asks for Face ID itself.
@MainActor
enum LockScreen {
    /// At launch, before an intent can run (the app may be woken just for one, or for an
    /// activity the Mac started by push: its token goes to the Mac in use).
    static func install() {
        LockScreenActions.perform = { action in try await LockScreen.handle(action) }
        LockScreenActions.show = { session in await LockScreen.show(session: session) }
        EdenLiveActivities.shared.listen(api: macInUse())
    }

    /// The Mac in use, from what's kept (nil in the demo, or with none paired).
    static func macInUse() -> JarvisAPI? {
        #if DEBUG
        if EdenDebug.fixtures { return nil }
        #endif
        return MacStore.current(in: MacStore.load().filter(\.isPinned))?.api
    }

    static func handle(_ action: LockScreenActions.Action) async throws -> LockScreenActions.Outcome {
        switch action {
        case let .allow(card, choice, session):
            guard DeviceLock.isUnlocked() else { return .openApp(session: session) }
            // (A command or an "always" asks Face ID in the app, as its card there does: an
            // unlocked phone isn't the owner's face. The app opens on it.)
            if await needsOwnerCheck(card: card, choice: choice) { return .openApp(session: session) }
            try await answer(card: card, choice: choice, feedback: nil, session: session)
        case let .deny(card, choice, session):
            try await answer(card: card, choice: choice, feedback: nil, session: session)
        case let .stop(session):
            guard let backend = backends().first else { throw LockScreenActions.Problem.notInApp }
            _ = try await backend.stop(id: session)
            await settle(session: session)
        }
        return .done
    }

    static func show(session: Int) {
        PushRegistrar.shared.open(session: session)
    }

    /// Whether this yes needs Face ID in the app (PhoneCard.needsFaceID: a command, an
    /// "always"), as the Mac has the card now. When a Mac's list didn't come, it's taken to:
    /// the app opens, and its card asks.
    static func needsOwnerCheck(card: String, choice: String) async -> Bool {
        var unknown = false
        for backend in backends() {
            do {
                let home = try await backend.home()
                if let found = home.attention.first(where: { $0.id == card }) {
                    guard let picked = found.approval.choices.first(where: { $0.id == choice }) else { return true }
                    return found.needsFaceID(picked)
                }
            } catch {
                unknown = true
            }
        }
        return unknown
    }

    /// The card's answer, to the Mac in use (then any other paired one: the card is only up
    /// on one). Throws .gone when no Mac has it up any more (answered at the Mac, or it timed
    /// out), .refused with the Mac's words when the Mac that has it won't take this answer
    /// from the phone (only the Mac may allow it), .failed with the words when a Mac couldn't
    /// be reached.
    static func answer(card: String, choice: String, feedback: String?, session: Int?) async throws {
        var problem: String?
        var refused: String?
        for backend in backends() {
            do {
                if try await backend.answer(card: card, choice: choice, feedback: feedback).ok {
                    if let session { await settle(session: session) }
                    return
                }
            } catch JarvisError.gone {
                continue  // (not up on that Mac)
            } catch JarvisError.rejected(let words) {
                refused = EdenCodeProblem.ours(words)
            } catch {
                problem = EdenCodeProblem.describe(error) ?? "Couldn’t reach your Mac."
            }
        }
        if problem == nil || refused != nil, let session { await settle(session: session) }  // (show what's true now)
        if let refused { throw LockScreenActions.Problem.refused(refused) }
        throw problem.map(LockScreenActions.Problem.failed) ?? LockScreenActions.Problem.gone
    }

    /// The session's activity as the Mac now has it (the ask gone, or stopped), and the app's
    /// own lists.
    static func settle(session: Int) async {
        let key = "code:\(session)"
        let found = (try? await backends().first?.liveStates(ids: [session]))?[key]
        let now = Date()
        for activity in Activity<JarvisActivityAttributes>.activities where activity.attributes.key == key {
            if let found {
                if found.ended {
                    await activity.end(ActivityContent(state: found.state, staleDate: nil), dismissalPolicy: .after(now.addingTimeInterval(15 * 60)))
                } else {
                    await activity.update(EdenLiveActivities.content(found.state, now: now))
                }
            } else if activity.content.state.ask != nil {
                // (no word from the Mac yet: the ask is answered, it carries on)
                var state = activity.content.state
                state.ask = nil
                state.needsYou = false
                state.status = "Working"
                state.updatedAt = now.timeIntervalSince1970
                await activity.update(EdenLiveActivities.content(state, now: now))
            }
        }
        await PushRegistrar.shared.store?.refreshHome()
    }

    /// The tests' backends (nil: the real ones).
    static var backendsForTests: [any CodeBackend]?
    /// The tests' owner check (nil: OwnerCheck.confirm, Face ID or the passcode).
    nonisolated(unsafe) static var ownerCheckForTests: ((String) async -> Bool)?
    /// The tests' answer to whether the app is in front (nil: UIApplication's state).
    nonisolated(unsafe) static var inFrontForTests: Bool?

    /// Where answers go: the store's backend while the app runs (the demo's, in the demo), else
    /// the Mac in use, then the other pinned Macs.
    static func backends() -> [any CodeBackend] {
        if let testing = backendsForTests { return testing }
        if let store = PushRegistrar.shared.store, let backend = store.backend, store.demo { return [backend] }
        #if DEBUG
        if EdenDebug.fixtures { return [DemoBackend.shared] }
        #endif
        let macs = MacStore.load().filter(\.isPinned)
        let current = MacStore.current(in: macs)
        let ordered = (current.map { [$0] } ?? []) + macs.filter { mac in current.map { !PairingStore.same($0, mac) } ?? true }
        var found: [any CodeBackend] = ordered.map { LiveBackend(api: $0.api) }
        if let store = PushRegistrar.shared.store, let backend = store.backend {
            found = [backend] + found.dropFirst(current == nil ? 0 : 1)
        }
        return found
    }

    /// The keys that open the words the Macs seal for this iPhone (EdenCodeCommon/Sealed.swift),
    /// for the widgets and the notification extension: one per paired Mac.
    static func keepKeys() {
        Sealed.keep(tokens: MacStore.load().filter(\.isPinned).map(\.token))
        DeviceLock.prepare()
    }

    // MARK: - The notification's actions

    /// Allow, Deny or Reply instead… on an ask's notification (where no Live Activity showed
    /// it). When the Mac didn't get it, the notification comes back to try again; when the
    /// Mac won't take it from the phone, what it said comes instead, without buttons.
    nonisolated static func answer(action: String, text: String?, userInfo: [AnyHashable: Any]) async {
        guard let push = JarvisPush(userInfo: userInfo),
              let request = NotificationActionHandler.request(actionIdentifier: action, text: text, userInfo: userInfo) else { return }
        // Allow takes the same check as the app's card (R2-63). iOS asked for the phone to be
        // unlocked (.authenticationRequired); this checks it is. On a card that asks Face ID in
        // the app (a command, an "always"), the card's own check runs here when the app is in
        // front; in the background Face ID can't ask, so nothing goes and a tap on what comes
        // instead opens the app on it.
        if action == NotificationCategories.allow {
            guard await MainActor.run(body: { DeviceLock.isUnlocked() }) else {
                await notify(push, userInfo: userInfo, id: "locked-\(push.id)", body: "Unlock your iPhone to allow this, or open Eden Code.",
                             category: EdenCodeNotifications.headsUp)
                return
            }
            if await needsOwnerCheck(card: request.id, choice: request.sent.choice) {
                let inFront = await MainActor.run { inFrontForTests ?? (UIApplication.shared.applicationState == .active) }
                let check = ownerCheckForTests ?? { await OwnerCheck.confirm($0) }
                guard inFront, await check("Allow this on your Mac") else {
                    await notify(push, userInfo: userInfo, id: "faceid-\(push.id)", body: "Open Eden Code to allow this with Face ID.",
                                 category: EdenCodeNotifications.headsUp)
                    return
                }
            }
        }
        do {
            try await answer(card: request.id, choice: request.sent.choice, feedback: request.sent.feedback, session: push.taskID)
        } catch LockScreenActions.Problem.failed(let words) {
            // The Mac didn't get it while the card may still be up: the ask comes back.
            let why = words.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            await notify(push, userInfo: userInfo, id: "retry-\(push.id)", body: "Your Mac didn’t get that answer (\(why)). Try again, or open Eden Code.",
                         category: (userInfo["aps"] as? [String: Any])?["category"] as? String ?? EdenCodeNotifications.codeApproval)
        } catch LockScreenActions.Problem.refused(let words) {
            // (only the Mac may allow it: tapping this opens the session)
            await notify(push, userInfo: userInfo, id: "refused-\(push.id)", body: words, category: EdenCodeNotifications.headsUp)
        } catch {
            // (already answered, or gone: nothing to try again)
        }
    }

    /// The ask's notification again, in the owner's words when this phone can open them.
    nonisolated private static func notify(_ push: JarvisPush, userInfo: [AnyHashable: Any], id: String, body: String, category: String) async {
        let content = UNMutableNotificationContent()
        let sealed = ((userInfo["eden_code"] as? [String: Any])?["sealed"] as? String).flatMap { Sealed.open($0) }
        content.title = sealed?["title"] ?? (push.title.isEmpty ? "Eden Code needs your OK" : push.title)
        content.body = body
        content.categoryIdentifier = category
        content.threadIdentifier = push.taskID.map { "code-\($0)" } ?? "approvals"
        content.userInfo = userInfo
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// Eden Code's own notification categories (its Mac's companion_push): an Eden Code ask with
/// Allow (the phone unlocked first: Face ID), Deny (in red, works locked) and Reply instead…
/// (a no with what to do instead, also unlocked first, since it steers the session); "Always"
/// is only offered in the app, where the whole command shows. An ask only the Mac may allow
/// (Touch ID there) has Deny and Reply instead… only.
enum EdenCodeNotifications {
    static let codeApproval = "EDEN_CODE_CODE_APPROVAL"
    static let codeMacOnly = "EDEN_CODE_CODE_MAC_ONLY"
    static let approval = "EDEN_CODE_APPROVAL"
    static let headsUp = "EDEN_CODE_HEADSUP"

    static func categories() -> Set<UNNotificationCategory> {
        let allow = UNNotificationAction(identifier: NotificationCategories.allow, title: "Allow", options: [.authenticationRequired],
                                         icon: UNNotificationActionIcon(systemImageName: "faceid"))
        let deny = UNNotificationAction(identifier: NotificationCategories.deny, title: "Deny", options: [.destructive],
                                        icon: UNNotificationActionIcon(systemImageName: "xmark"))
        let reply = UNTextInputNotificationAction(identifier: NotificationCategories.denyReason, title: "Reply instead…",
                                                  options: [.authenticationRequired],
                                                  icon: UNNotificationActionIcon(systemImageName: "arrowshape.turn.up.left"),
                                                  textInputButtonTitle: "Send", textInputPlaceholder: "Say what to do instead")
        let ask = UNNotificationCategory(identifier: codeApproval, actions: [allow, deny, reply], intentIdentifiers: [],
                                         hiddenPreviewsBodyPlaceholder: "Eden Code needs your OK", options: [])
        let macOnly = UNNotificationCategory(identifier: codeMacOnly, actions: [deny, reply], intentIdentifiers: [],
                                             hiddenPreviewsBodyPlaceholder: "Eden Code needs your OK", options: [])
        let plain = [approval, headsUp].map { UNNotificationCategory(identifier: $0, actions: [], intentIdentifiers: [], options: []) }
        return Set([ask, macOnly] + plain)
    }

    /// On the iPhone only: the iPad's notifications stay as they were (the redesign is the
    /// iPhone's).
    @MainActor static func register(idiom: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom) {
        guard idiom == .phone else { return }
        UNUserNotificationCenter.current().setNotificationCategories(categories())
    }
}

/// Whether the phone is unlocked now: a Keychain item only readable while it is
/// (kSecAttrAccessibleWhenUnlockedThisDeviceOnly), written while the app is in front. Locked,
/// reading it fails with errSecInteractionNotAllowed.
enum DeviceLock {
    private static let service = "com.askeden.jarvis.edencode.unlocked"
    private static let account = "probe"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func prepare() {
        var read = query
        read[kSecReturnData as String] = false
        guard SecItemCopyMatching(read as CFDictionary, nil) == errSecItemNotFound else { return }
        var item = query
        item[kSecValueData as String] = Data("1".utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    /// The tests' lock (nil: the phone's).
    nonisolated(unsafe) static var unlockedForTests: Bool?

    static func isUnlocked() -> Bool {
        if let testing = unlockedForTests { return testing }
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        switch SecItemCopyMatching(read as CFDictionary, &found) {
        case errSecSuccess: return true
        case errSecInteractionNotAllowed: return false
        default: return UIApplication.shared.isProtectedDataAvailable
        }
    }
}

#if DEBUG
/// The Lock Screen mockup's Live Activities, on the demo (-EDENCODELiveDemo all|asking|working|
/// done, or none: only the last ones cleared), for screenshots and the UI tests: started while
/// the app is in front, kept current by the demo's own state; and its ask as a notification
/// (-EDENCODENotifyDemo).
@MainActor
enum LockScreenDemo {
    private static var shown = false

    static func show(backend: (any CodeBackend)?) async {
        // (In front, starting up included: the first home answer can come while the app is still
        // inactive, and the next only 5 s later.)
        guard !shown, let backend, let mode = EdenDebug.liveDemo, UIApplication.shared.applicationState != .background else { return }
        shown = true
        for activity in Activity<JarvisActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        let order: [Int] = switch mode {
        case "none": []
        case "asking": [6]
        case "working": [5]
        case "done": [4]
        default: [4, 7, 5, 6]  // (the newest first on the Lock Screen: the ask on top, the receipt last)
        }
        let states = (try? await backend.liveStates(ids: order)) ?? [:]
        let now = Date()
        for id in order {
            guard let found = states["code:\(id)"] else { continue }
            let attributes = JarvisActivityAttributes(kind: .code, itemID: String(id))
            guard let activity = try? Activity.request(attributes: attributes, content: EdenLiveActivities.content(found.state, now: now), pushType: nil) else { continue }
            if found.ended {
                await activity.end(ActivityContent(state: found.state, staleDate: nil), dismissalPolicy: .after(now.addingTimeInterval(3600)))
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// The demo's ask as the Mac's push would show it, with its actions (Allow, Deny, Reply
    /// instead…): a local notification a few seconds after notifications are allowed
    /// (-EDENCODENotifyDemo YES: 4 s; a number: that many).
    static func notify() async {
        guard EdenDebug.notifyDemo else { return }
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        let request = UNNotificationRequest(identifier: "demo-ask", content: askContent(),
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: EdenDebug.notifyDelay, repeats: false))
        try? await center.add(request)
    }

    /// The demo's ask, as the Mac's push says it (its category: Allow, Deny, Reply instead…).
    static func askContent() -> UNMutableNotificationContent {
        let card = DemoBackend.migrationCard
        let content = UNMutableNotificationContent()
        content.title = "Passkey sign-in needs your OK"
        content.body = "Run a database migration on your Mac.\n\(card.approval.detail)"
        content.categoryIdentifier = EdenCodeNotifications.codeApproval
        content.threadIdentifier = "code-6"
        // (Active, not time-sensitive: Eden Code hasn't the Time Sensitive Notifications
        // entitlement, so its pushes come as active too.)
        content.interruptionLevel = .active
        content.userInfo = ["eden_code": ["kind": "code_approval", "id": card.id, "task_id": 6,
                                          "choices": card.approval.choices.map { ["id": $0.id, "label": $0.label] }]]
        return content
    }
}
#endif
