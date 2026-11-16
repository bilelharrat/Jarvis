import LocalAuthentication

/// Face ID (or the passcode) before something that runs things on the Mac from the iPhone:
/// a "!" command, Bypass permissions, an "always allow".
enum OwnerCheck {
    static func confirm(_ reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return true  // no passcode on this iPhone: nothing to check against
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    /// The check this iPhone does: what a button that asks for it should say.
    enum Biometry: Equatable { case faceID, touchID, opticID, passcode }

    static func biometry() -> Biometry {
        let context = LAContext()
        var error: NSError?
        // (biometryType is set by the call, whatever it answers: a phone with Face ID not set up
        // still has Face ID, and the passcode stands in until it is.)
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        default: return .passcode
        }
    }
}
