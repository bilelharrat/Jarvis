import AppIntents
import Foundation

// Shared by the Eden Code app and its widgets: the Lock Screen's and the Dynamic Island's
// buttons. A LiveActivityIntent runs in the app's process (woken in the background when it
// isn't open), where LockScreenActions.perform answers the Mac; the widgets only draw them.

/// What a Live Activity's button asks the app to do.
enum LockScreenActions {
    enum Action: Equatable, Sendable {
        /// The card's one-time yes.
        case allow(card: String, choice: String, session: Int)
        /// The card's no.
        case deny(card: String, choice: String, session: Int)
        /// Stop the session's turn.
        case stop(session: Int)
    }

    enum Outcome: Equatable, Sendable {
        case done
        /// Not here: the app opens on the session, where Allow asks for Face ID itself.
        case openApp(session: Int)
    }

    enum Problem: Error, Equatable, CustomLocalizedStringResourceConvertible {
        case notInApp
        /// No Mac has the card up any more (answered at the Mac, or it timed out).
        case gone
        /// A Mac couldn't be reached: what happened, in words.
        case failed(String)
        /// The Mac that has the card won't take this answer from the phone (only the Mac may
        /// allow it): what it said.
        case refused(String)

        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .notInApp: "Open Eden Code to answer."
            case .gone: "That card isn’t up any more."
            case .failed(let words), .refused(let words): "\(words)"
            }
        }
    }

    /// Set by the app at launch (EdenCode/Services/LockScreen.swift); nil in the widgets.
    nonisolated(unsafe) static var perform: (@Sendable (Action) async throws -> Outcome)?
    /// Brings the session up once the app is in front.
    nonisolated(unsafe) static var show: (@Sendable (Int) async -> Void)?
}

/// Allow, on an ask: only after Face ID or the passcode (iOS asks before it runs, as it does
/// to unlock), and the app checks the phone really is unlocked before it answers; when it
/// isn't, the app opens on the session instead, where Allow asks for Face ID itself.
struct AllowAskIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Allow"
    static let description = IntentDescription("Allows what an Eden Code session asks, after Face ID or your passcode.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    static let isDiscoverable = false

    @Parameter(title: "Card") var card: String
    @Parameter(title: "Answer") var choice: String
    @Parameter(title: "Session") var session: Int

    init() {}

    init(card: String, choice: String, session: Int) {
        self.card = card
        self.choice = choice
        self.session = session
    }

    func perform() async throws -> some IntentResult {
        guard let perform = LockScreenActions.perform else { throw LockScreenActions.Problem.notInApp }
        if case .openApp(let session) = try await perform(.allow(card: card, choice: choice, session: session)) {
            try await continueInForeground(nil, alwaysConfirm: false)
            await LockScreenActions.show?(session)
        }
        return .result()
    }
}

/// Deny, on an ask: works without unlocking (saying no never needs Face ID).
struct DenyAskIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Deny"
    static let description = IntentDescription("Says no to what an Eden Code session asks.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static let isDiscoverable = false

    @Parameter(title: "Card") var card: String
    @Parameter(title: "Answer") var choice: String
    @Parameter(title: "Session") var session: Int

    init() {}

    init(card: String, choice: String, session: Int) {
        self.card = card
        self.choice = choice
        self.session = session
    }

    func perform() async throws -> some IntentResult {
        guard let perform = LockScreenActions.perform else { throw LockScreenActions.Problem.notInApp }
        _ = try await perform(.deny(card: card, choice: choice, session: session))
        return .result()
    }
}

/// Stop, on a working session: stops its turn on the Mac, as the app's Stop does.
struct StopSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop"
    static let description = IntentDescription("Stops what an Eden Code session is doing.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static let isDiscoverable = false

    @Parameter(title: "Session") var session: Int

    init() {}

    init(session: Int) {
        self.session = session
    }

    func perform() async throws -> some IntentResult {
        guard let perform = LockScreenActions.perform else { throw LockScreenActions.Problem.notInApp }
        _ = try await perform(.stop(session: session))
        return .result()
    }
}
