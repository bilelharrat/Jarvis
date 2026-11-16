import LocalAuthentication

/// Face ID (or the passcode) before something that runs things on the Mac from the iPhone:
/// a "!" command, Bypass permissions, an "always allow", the terminal.
///
/// The check is .deviceOwnerAuthentication: Face ID, Touch ID or Optic ID first, and the
/// iPhone's passcode when that fails, is locked out or isn't set up (R2-62).
enum OwnerCheck {
    /// What the iPhone can check the owner with right now.
    enum Lock: Equatable {
        /// Face ID or the passcode asks.
        case ask
        /// No passcode on this iPhone: nothing can check the owner, so it's allowed as before,
        /// and Settings says to set one (passcodeNote).
        case noPasscode
        /// The check can't run now (not in the foreground, a broken context): refused, and
        /// asked again next time.
        case unavailable
    }

    /// canEvaluatePolicy's answer as a Lock: only "no passcode set" lets the action through
    /// unchecked.
    static func lock(canEvaluate: Bool, error: LAError.Code?) -> Lock {
        if canEvaluate { return .ask }
        return error == .passcodeNotSet ? .noPasscode : .unavailable
    }

    static func lock() -> Lock {
        let context = LAContext()
        var error: NSError?
        let can = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        return lock(canEvaluate: can, error: error.flatMap { LAError.Code(rawValue: $0.code) })
    }

    static func confirm(_ reason: String) async -> Bool {
        switch lock() {
        case .noPasscode: return true  // nothing to check against: Settings asks for a passcode
        case .unavailable: return false
        case .ask:
            return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        }
    }

    /// Settings' line on an iPhone or iPad with no passcode: Face ID can't protect anything
    /// until one is set, so the terminal and approvals go through unchecked meanwhile.
    static func passcodeNote(_ lock: Lock, device: String) -> String? {
        lock == .noPasscode ? "Set a passcode on this \(device) so Face ID can protect the terminal and approvals." : nil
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
