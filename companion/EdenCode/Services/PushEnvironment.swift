import Foundation

/// Which of Apple's two push services (APNs) this build's tokens belong to, in the words the
/// Mac takes (Eden Code's push.py, HOSTS): "sandbox" for a build signed for development (Xcode
/// on a device, the simulator), "production" for TestFlight, the App Store and ad hoc builds.
/// A token sent to the other one never arrives.
///
/// Read from the build's own provisioning profile, not guessed from Debug or Release: a Release
/// build run from Xcode is still signed for development. (Debug builds used to say
/// "development", which the Mac turned down, so they registered no pushes at all.)
enum PushEnvironment {
    static let sandbox = "sandbox"
    static let production = "production"

    /// This build's, read once.
    static let current: String = {
        #if targetEnvironment(simulator)
        return sandbox
        #else
        let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
        return from(profile: url.flatMap { try? Data(contentsOf: $0) })
        #endif
    }()

    /// From the app's embedded provisioning profile: its aps-environment entitlement. TestFlight
    /// and App Store builds carry no profile (Apple signs them): production. A profile that
    /// can't be read falls back on the build configuration.
    static func from(profile: Data?, debugBuild: Bool = isDebugBuild) -> String {
        guard let profile else { return production }
        // (The profile is a signed CMS envelope with its property list inside as plain XML.)
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: profile.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let aps = entitlements["aps-environment"] as? String
        else { return debugBuild ? sandbox : production }
        return aps == "development" ? sandbox : production
    }

    static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}
