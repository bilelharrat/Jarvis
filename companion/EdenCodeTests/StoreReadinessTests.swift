import UIKit
import XCTest
@testable import EdenCode

/// What App Store Review and App Store Connect look at, checked on the built app (the test
/// host, EdenCode.app, with its two extensions inside): each bundle's privacy manifest, the
/// names and permission prompts people see, the launch screen, the push service the Mac is
/// told, and the companion's words that must never show here. The list and what the owner
/// does in App Store Connect: Eden Code/docs/app-store/CHECKLIST.md.
final class StoreReadinessTests: XCTestCase {
    private let app = Bundle.main

    private func plugIn(_ name: String) throws -> Bundle {
        let url = try XCTUnwrap(app.builtInPlugInsURL).appendingPathComponent("\(name).appex")
        return try XCTUnwrap(Bundle(url: url), "no \(name).appex in the app")
    }

    private var bundles: [Bundle] {
        get throws { try [app, plugIn("EdenCodeWidgets"), plugIn("EdenCodeNotify")] }
    }

    private func manifest(_ bundle: Bundle) throws -> [String: Any] {
        let name = bundle.bundleURL.lastPathComponent
        let url = try XCTUnwrap(bundle.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"), "no privacy manifest in \(name)")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try XCTUnwrap(plist as? [String: Any], name)
    }

    private func reasons(_ manifest: [String: Any]) -> [String: [String]] {
        let types = manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
        var out: [String: [String]] = [:]
        for item in types {
            if let type = item["NSPrivacyAccessedAPIType"] as? String {
                out[type] = item["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []
            }
        }
        return out
    }

    // MARK: - Privacy manifests

    func testTheAppAndBothExtensionsCarryAPrivacyManifest() throws {
        for bundle in try bundles {
            let name = bundle.bundleURL.lastPathComponent
            let manifest = try manifest(bundle)
            XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false, name)
            XCTAssertEqual((manifest["NSPrivacyTrackingDomains"] as? [String])?.count, 0, name)
            // UserDefaults is the one required-reason API the code uses (the app's own and the
            // extension's own defaults; no App Group suite, file timestamps, boot time or disk space).
            XCTAssertEqual(reasons(manifest), ["NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"]], name)
        }
        // What askeden.com gets when the relay is used: the account's sign-in for this device.
        let collected = try manifest(app)["NSPrivacyCollectedDataTypes"] as? [[String: Any]] ?? []
        XCTAssertEqual(Set(collected.compactMap { $0["NSPrivacyCollectedDataType"] as? String }),
                       ["NSPrivacyCollectedDataTypeUserID", "NSPrivacyCollectedDataTypeDeviceID"])
        for item in collected {
            XCTAssertEqual(item["NSPrivacyCollectedDataTypeTracking"] as? Bool, false)
            XCTAssertEqual(item["NSPrivacyCollectedDataTypeLinked"] as? Bool, true)
            XCTAssertEqual(item["NSPrivacyCollectedDataTypePurposes"] as? [String], ["NSPrivacyCollectedDataTypePurposeAppFunctionality"])
        }
        for name in ["EdenCodeWidgets", "EdenCodeNotify"] {
            XCTAssertEqual((try manifest(plugIn(name))["NSPrivacyCollectedDataTypes"] as? [Any])?.count, 0, "\(name) sends nothing anywhere")
        }
    }

    // MARK: - Info.plist

    func testEveryNameAndPromptPeopleReadSaysEdenCode() throws {
        let visible = try NSRegularExpression(pattern: #"^(CFBundleDisplayName|CFBundleName|NS\w+UsageDescription)$"#)
        for bundle in try bundles {
            let name = bundle.bundleURL.lastPathComponent
            let info = try XCTUnwrap(bundle.infoDictionary, name)
            XCTAssertEqual(info["CFBundleDisplayName"] as? String, "Eden Code", name)
            XCTAssertEqual(info["ITSAppUsesNonExemptEncryption"] as? Bool, false, name)
            for (key, value) in info {
                guard let words = value as? String,
                      visible.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil else { continue }
                XCTAssertNil(words.range(of: "jarvis|secretary", options: [.regularExpression, .caseInsensitive]), "\(name) \(key): \(words)")
                XCTAssertFalse(words.contains("—"), "\(name) \(key) has an em dash")
            }
        }
    }

    func testTheAppAsksOnlyForWhatItUses() throws {
        let info = try XCTUnwrap(app.infoDictionary)
        // Camera (the pairing code), Face ID (before a command runs), microphone and speech
        // (dictation), local network (the Mac). Pictures come through the system's picker,
        // which needs no permission; nothing reads contacts, location, calendars or health.
        let prompts = Set(info.keys.filter { $0.hasSuffix("UsageDescription") })
        XCTAssertEqual(prompts, ["NSCameraUsageDescription", "NSFaceIDUsageDescription", "NSMicrophoneUsageDescription",
                                 "NSSpeechRecognitionUsageDescription", "NSLocalNetworkUsageDescription"])
        for key in prompts {
            XCTAssertTrue((info[key] as? String ?? "").contains("Eden Code"), "\(key) doesn't say whose it is")
        }
        XCTAssertNil(info["NSBonjourServices"], "the app browses for no Bonjour service")
        // The Mac's quiet push about its sleep is the only background work.
        XCTAssertEqual(info["UIBackgroundModes"] as? [String], ["remote-notification"])
        XCTAssertEqual(info["NSSupportsLiveActivities"] as? Bool, true)
    }

    func testTheIPadCanMultitaskAndTheLaunchScreenIsTheAppsOwnBackground() throws {
        // (The file itself: on an iPhone, Bundle's infoDictionary drops the ~ipad keys.)
        let info = try XCTUnwrap(NSDictionary(contentsOf: app.bundleURL.appendingPathComponent("Info.plist")) as? [String: Any])
        XCTAssertEqual(info["UIRequiresFullScreen"] as? Bool, false)
        XCTAssertEqual(Set(info["UISupportedInterfaceOrientations~ipad"] as? [String] ?? []), [
            "UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown",
            "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight",
        ], "Split View and Slide Over want every orientation")
        let launch = try XCTUnwrap(info["UILaunchScreen"] as? [String: Any])
        let name = try XCTUnwrap(launch["UIColorName"] as? String)
        let color = try XCTUnwrap(UIColor(named: name, in: app, compatibleWith: nil), "\(name) isn't in the asset catalog")
        // EdenBackground's base colours (EdenTheme.swift), so the app doesn't open on a blue flash.
        XCTAssertEqual(hex(color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))), 0xE4EAF6)
        XCTAssertEqual(hex(color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))), 0x0E1220)
    }

    private func hex(_ color: UIColor) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UInt32((r * 255).rounded()) << 16 | UInt32((g * 255).rounded()) << 8 | UInt32((b * 255).rounded())
    }

    // MARK: - Push

    /// The Mac takes "sandbox" or "production" (push.py's HOSTS) and turns anything else down:
    /// Debug builds said "development" and so registered no pushes at all.
    func testThePushServiceIsNamedAsTheMacNamesIt() {
        func profile(_ aps: String?) -> Data {
            var plist = #"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict>"#
            if let aps { plist += "<key>aps-environment</key><string>\(aps)</string>" }
            plist += "</dict></dict></plist>"
            return Data([0x30, 0x80, 0x06, 0x09]) + Data(plist.utf8) + Data([0xA0, 0x82, 0x00, 0x00])
        }
        XCTAssertEqual(PushEnvironment.from(profile: profile("development")), "sandbox")
        XCTAssertEqual(PushEnvironment.from(profile: profile("production")), "production", "an ad hoc build")
        XCTAssertEqual(PushEnvironment.from(profile: nil), "production", "TestFlight and the App Store carry no profile")
        XCTAssertEqual(PushEnvironment.from(profile: profile(nil), debugBuild: true), "sandbox")
        XCTAssertEqual(PushEnvironment.from(profile: Data("not a profile".utf8), debugBuild: false), "production")
        XCTAssertTrue(["sandbox", "production"].contains(PushEnvironment.current))
        #if targetEnvironment(simulator)
        XCTAssertEqual(PushEnvironment.current, "sandbox")
        #endif
    }

    // MARK: - The companion's words

    func testACardWithNoQuestionSaysEdenCodeNotTheCompanionsName() throws {
        func card(_ json: String) throws -> PhoneCard { try LiveBackend.decode(PhoneCard.self, Data(json.utf8)) }
        XCTAssertEqual(try card(#"{"id": "c9", "task_id": 5, "choices": []}"#).approval.question, "Eden Code needs your OK.")
        XCTAssertEqual(try card(#"{"id": "c9", "question": "  ", "choices": []}"#).approval.question, "Eden Code needs your OK.")
        XCTAssertEqual(try card(#"{"id": "c9", "question": "Run npm test?", "choices": []}"#).approval.question, "Run npm test?")
    }
}
