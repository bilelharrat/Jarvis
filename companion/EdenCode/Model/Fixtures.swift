#if DEBUG
import Foundation

/// Debug-build-only launch arguments (the companion's DebugLaunch pattern), e.g.
///
///     xcrun simctl launch <device> com.askeden.jarvis.edencode -EDENCODEFixtures YES -EDENCODEOpen session:5
///
/// -EDENCODEFixtures YES: the demo's sample sessions (DemoBackend) instead of a Mac, for screenshots.
/// -EDENCODEOpen session:<id> | changes:<id> | approve | drawer | inbox | queue | settings | new | pair
/// -EDENCODEServer host:port -EDENCODECode 123456: pairs with a test Mac at launch.
/// -EDENCODEReset YES: forgets every paired Mac.
/// -EDENCODESearch <words> [-EDENCODESearchProject <name>]: the drawer's search, typed.
/// None of this exists in Release builds.
enum EdenDebug {
    private static var defaults: UserDefaults { .standard }
    static var fixtures: Bool { defaults.bool(forKey: "EDENCODEFixtures") }
    static var open: String? { defaults.string(forKey: "EDENCODEOpen") }
    /// -EDENCODESkipUnlock YES: no Face ID before the Mac's window (the simulator, for tests).
    static var skipUnlock: Bool { defaults.bool(forKey: "EDENCODESkipUnlock") }
    /// -EDENCODEDeviceLock ask | noPasscode: what the terminal's lock takes this device's
    /// passcode to be (the simulator has none of its own to set, for the UI tests).
    static var deviceLock: OwnerCheck.Lock? {
        switch defaults.string(forKey: "EDENCODEDeviceLock") {
        case "ask": .ask
        case "noPasscode": .noPasscode
        default: nil
        }
    }
    static var server: String? { defaults.string(forKey: "EDENCODEServer") }
    static var code: String? { defaults.string(forKey: "EDENCODECode") }
    static var reset: Bool { defaults.bool(forKey: "EDENCODEReset") }
    static var typed: String? { defaults.string(forKey: "EDENCODETyped") }
    static var composerOpen: Bool { defaults.bool(forKey: "EDENCODEComposerOpen") }
    static var focus: Bool { defaults.bool(forKey: "EDENCODEFocus") }
    /// -EDENCODEDark YES: the app drawn dark whatever the phone's setting (the accessibility
    /// audit's dark pass: XCUIDevice's appearance doesn't reach the app on the iOS 27 simulator).
    static var dark: Bool { defaults.bool(forKey: "EDENCODEDark") }
    /// -EDENCODEStoreShots YES: the App Store's pictures (AppStoreShotsUITests): the demo's
    /// sample sessions as a paired Mac shows them, without the demo's strip.
    static var storeShots: Bool { defaults.bool(forKey: "EDENCODEStoreShots") }
    /// -EDENCODEModels YES: the model list open over the input bar (for screenshots).
    static var models: Bool { defaults.bool(forKey: "EDENCODEModels") }
    /// -EDENCODESearch <words>: typed into the drawer's search (with -EDENCODEOpen drawer).
    static var search: String? { defaults.string(forKey: "EDENCODESearch") }
    /// -EDENCODESearchProject <name>: the search kept to one project.
    static var searchProject: String? { defaults.string(forKey: "EDENCODESearchProject") }
    /// -EDENCODESearchSlowCode <ms>: the demo's search finds the code slowly, as a big project's
    /// git grep does: its first answer for new words comes with the code cut short, and the
    /// one asked for again takes this long ("Searching…" on Code, 02-search-a and a-3).
    static var searchSlowCode: Int { defaults.integer(forKey: "EDENCODESearchSlowCode") }
    /// -EDENCODEStream YES: the long session (session:99) works on, streaming a reply.
    static var stream: Bool { defaults.bool(forKey: "EDENCODEStream") }
    /// -EDENCODEPageDelay <ms>: a session's first page, and each older one, take this long to come (a relay's).
    static var pageDelay: Int { defaults.integer(forKey: "EDENCODEPageDelay") }
    /// -EDENCODELiveTurn YES: "Resume after restart" (session:11) is still working on its second turn.
    static var liveTurn: Bool { defaults.bool(forKey: "EDENCODELiveTurn") }
    /// -EDENCODEBigDiff YES: the demo's changes add a 4,000-line file of 40 changes (a big
    /// diff, read on the phone: lazy rows, a page at a time).
    static var bigDiff: Bool { defaults.bool(forKey: "EDENCODEBigDiff") }
    /// -EDENCODELiveDemo all|asking|working|done|none: the demo's Live Activities, as the Lock
    /// Screen mockup has them (07-live-activity-b-1), started while the app is in front (none:
    /// the last ones cleared).
    static var liveDemo: String? { defaults.string(forKey: "EDENCODELiveDemo") }
    /// -EDENCODENotifyDemo YES: the demo's ask as a notification (its Lock Screen actions), a
    /// few seconds after launch. (A number too: bool(forKey:) reads "20" as NO, so the UI test
    /// that passed its delay never got its notification.)
    static var notifyDemo: Bool { defaults.bool(forKey: "EDENCODENotifyDemo") || defaults.double(forKey: "EDENCODENotifyDemo") > 0 }
    /// How long after notifications are allowed it comes: -EDENCODENotifyDemo <seconds>, else 4.
    static var notifyDelay: TimeInterval {
        let seconds = defaults.double(forKey: "EDENCODENotifyDemo")
        return seconds > 1 ? seconds : 4
    }
    /// -EDENCODEMacLink direct | relay | asleep: the demo's Mac reached straight (its default is
    /// through the relay, as 01-home-a has it), through the relay, or asleep (the foot line's
    /// states and the wake card, mockup 08-usage-connection-a-2).
    static var macLink: MacLink? {
        switch defaults.string(forKey: "EDENCODEMacLink") {
        case "direct": .direct
        case "relay": .relay
        case "asleep": .asleep
        case "unreachable": .unreachable
        default: nil
        }
    }
    /// -EDENCODEUsageNear YES: the demo's Claude 5-hour limit (you@example.com's) at 86 %, warned,
    /// resetting in 24 min (mockup a-3).
    static var usageNear: Bool { defaults.bool(forKey: "EDENCODEUsageNear") }
}
#endif
