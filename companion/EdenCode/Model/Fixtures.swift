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
    static var server: String? { defaults.string(forKey: "EDENCODEServer") }
    static var code: String? { defaults.string(forKey: "EDENCODECode") }
    static var reset: Bool { defaults.bool(forKey: "EDENCODEReset") }
    static var typed: String? { defaults.string(forKey: "EDENCODETyped") }
    static var composerOpen: Bool { defaults.bool(forKey: "EDENCODEComposerOpen") }
    static var focus: Bool { defaults.bool(forKey: "EDENCODEFocus") }
    /// -EDENCODEModels YES: the model list open over the input bar (for screenshots).
    static var models: Bool { defaults.bool(forKey: "EDENCODEModels") }
    /// -EDENCODESearch <words>: typed into the drawer's search (with -EDENCODEOpen drawer).
    static var search: String? { defaults.string(forKey: "EDENCODESearch") }
    /// -EDENCODESearchProject <name>: the search kept to one project.
    static var searchProject: String? { defaults.string(forKey: "EDENCODESearchProject") }
    /// -EDENCODEStream YES: the long session (session:99) works on, streaming a reply.
    static var stream: Bool { defaults.bool(forKey: "EDENCODEStream") }
    /// -EDENCODEPageDelay <ms>: a session's first page, and each older one, take this long to come (a relay's).
    static var pageDelay: Int { defaults.integer(forKey: "EDENCODEPageDelay") }
    /// -EDENCODEMacLink relay | asleep: the demo's Mac reached through the relay, or asleep
    /// (the foot line's states and the wake card, mockup 08-usage-connection-a-2).
    static var macLink: MacLink? {
        switch defaults.string(forKey: "EDENCODEMacLink") {
        case "direct": .direct
        case "relay": .relay
        case "asleep": .asleep
        case "unreachable": .unreachable
        default: nil
        }
    }
    /// -EDENCODEUsageNear YES: the demo's 5-hour limit at 86 %, resetting in 24 min (mockup a-3).
    static var usageNear: Bool { defaults.bool(forKey: "EDENCODEUsageNear") }
}
#endif
