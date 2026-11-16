import SwiftUI
import WebKit
import XCTest
@testable import EdenCode

/// Pairing by QR (docs/eden-code-phone.md "Pairing by QR"; the Mac's side is
/// src/jarvis/features/code_phone_pair.py and tests/test_code_phone_pair.py): the payload
/// parser, the addresses tried in turn, and edencode://pair from the Camera app.
final class PairPayloadTests: XCTestCase {
    private let fp = String(repeating: "ab", count: 32)

    private func parse(_ text: String) -> PairPayload? {
        if case .success(let payload) = PairPayload.parse(text) { return payload }
        return nil
    }

    private func problem(_ text: String) -> PairPayload.Problem? {
        if case .failure(let why) = PairPayload.parse(text) { return why }
        return nil
    }

    func testReadsTheMacsPayloadExactlyAsItsBuilderWritesIt() throws {
        // (the string test_the_payload_has_the_fixed_format_in_order asserts on the Mac)
        let text = "edencode://pair?v=1&code=042917&host=Studio.local&ip=192.168.1.20&port=8765"
            + "&fp=\(fp)&name=Bilel%27s%20Mac%20Studio&ts=studio.tail1234.ts.net&relay=1"
        let payload = try XCTUnwrap(parse(text))
        XCTAssertEqual(payload.code, "042917")
        XCTAssertEqual(payload.host, "Studio.local")
        XCTAssertEqual(payload.ip, "192.168.1.20")
        XCTAssertEqual(payload.port, 8765)
        XCTAssertEqual(payload.fingerprint, fp)
        XCTAssertEqual(payload.macName, "Bilel's Mac Studio")
        XCTAssertEqual(payload.tailscale, "studio.tail1234.ts.net")
        XCTAssertTrue(payload.relay)
        XCTAssertEqual(payload.label, "Bilel's Mac Studio")
        XCTAssertEqual(payload.candidates.map(\.absoluteString),
                       ["https://Studio.local:8765", "https://192.168.1.20:8765", "https://studio.tail1234.ts.net:8765"])
    }

    func testOptionalPartsAnyOrderAndUnknownParameters() throws {
        let payload = try XCTUnwrap(parse("EDENCODE://pair?fp=\(fp.uppercased())&code=000001&v=1&host=mac.local&port=9000&later=x"))
        XCTAssertEqual(payload.fingerprint, fp)  // (normalized)
        XCTAssertNil(payload.ip)
        XCTAssertNil(payload.tailscale)
        XCTAssertNil(payload.macName)
        XCTAssertFalse(payload.relay)
        XCTAssertEqual(payload.label, "mac.local")
        XCTAssertEqual(payload.candidates.map(\.absoluteString), ["https://mac.local:9000"])
        // A form encoder's "+" is a space; the host given twice is tried once.
        let plus = try XCTUnwrap(parse("edencode://pair?v=1&code=123456&host=10.0.0.7&ip=10.0.0.7&fp=\(fp)&name=Mac+Mini"))
        XCTAssertEqual(plus.macName, "Mac Mini")
        XCTAssertEqual(plus.port, 8765)
        XCTAssertEqual(plus.candidates.count, 1)
    }

    func testRefusesWhatTheFormatDoesntAllow() {
        let good = "v=1&code=123456&host=mac.local&port=8765&fp=\(fp)"
        XCTAssertNotNil(parse("edencode://pair?\(good)"))
        XCTAssertEqual(problem("https://example.com/pair?\(good)"), .notEdenCode)
        XCTAssertEqual(problem("edencode://session/5"), .notEdenCode)
        XCTAssertEqual(problem("hello"), .notEdenCode)
        XCTAssertEqual(problem("edencode://pair?v=2&code=123456&host=mac.local&fp=\(fp)"), .newerVersion)
        for bad in [
            "code=123456&host=mac.local&fp=\(fp)",  // no version
            "v=1&code=12345&host=mac.local&fp=\(fp)",
            "v=1&code=1234567&host=mac.local&fp=\(fp)",
            "v=1&code=12a456&host=mac.local&fp=\(fp)",
            "v=1&code=%EF%BC%91%EF%BC%92%EF%BC%93%EF%BC%94%EF%BC%95%EF%BC%96&host=mac.local&fp=\(fp)",  // full-width
            "v=1&code=123456&fp=\(fp)",  // no host
            "v=1&code=123456&host=evil%20host&fp=\(fp)",
            "v=1&code=123456&host=a%2Fb&fp=\(fp)",
            "v=1&code=123456&host=user%40mac.local&fp=\(fp)",
            "v=1&code=123456&host=mac.local&fp=abc",
            "v=1&code=123456&host=mac.local",
            "v=1&code=123456&host=mac.local&port=0&fp=\(fp)",
            "v=1&code=123456&host=mac.local&port=70000&fp=\(fp)",
        ] {
            XCTAssertEqual(problem("edencode://pair?\(bad)"), .incomplete, bad)
        }
        // A bad optional address is dropped, not trusted.
        let odd = parse("edencode://pair?\(good)&ip=999.1.1.1&ts=a%20b")
        XCTAssertNil(odd?.ip)
        XCTAssertNil(odd?.tailscale)
    }

    /// Digits Swift counts as numbers but Int(_:) can't read (superscripts, fractions, other
    /// scripts' digits): a link from any web page or QR code with one in its ip crashed the app.
    func testAnAddressWithDigitsIntCantReadIsDroppedNotACrash() throws {
        let good = "v=1&code=123456&host=mac.local&port=8765&fp=\(fp)"
        for ip in ["1.2.3.%C2%B2", "10.0.0.%C2%BD", "%D9%A1.%D9%A2.%D9%A3.%D9%A4", "1.2.3.%EF%BC%94"] {
            let payload = try XCTUnwrap(parse("edencode://pair?\(good)&ip=\(ip)"), ip)
            XCTAssertNil(payload.ip, ip)
        }
        XCTAssertNil(PairPayload.ipv4("1.2.3.²"))
        XCTAssertNil(PairPayload.ipv4("1..3.4"))
        XCTAssertEqual(PairPayload.ipv4("192.168.1.20"), "192.168.1.20")
        XCTAssertEqual(PairPayload.ipv4("0.0.0.255"), "0.0.0.255")
        XCTAssertNil(PairPayload.ipv4("0.0.0.256"))
    }

    func testTheCompanionsOwnQRCodePairsToo() throws {
        let payload = try XCTUnwrap(parse("jarvis-pair://studio.local:8766?code=654321&fp=\(fp)&name=Studio"))
        XCTAssertEqual(payload.code, "654321")
        XCTAssertEqual(payload.candidates.map(\.absoluteString), ["https://studio.local:8766"])
        XCTAssertEqual(payload.macName, "Studio")
        XCTAssertEqual(problem("jarvis-pair://studio.local?code=1&fp=\(fp)"), .incomplete)
    }

    func testEveryProblemHasWordsForTheOwner() {
        for problem in [PairPayload.Problem.notEdenCode, .newerVersion, .incomplete] {
            XCTAssertFalse(PairPayload.message(problem).isEmpty)
        }
    }

    // MARK: - Pairing: each address in turn, the code offered once

    private func payload() -> PairPayload {
        PairPayload(code: "123456", host: "mac.local", ip: "10.0.0.7", port: 8765, fingerprint: fp,
                    macName: "Studio", tailscale: "studio.ts.net")
    }

    private func pairing(_ base: URL) -> Pairing {
        Pairing(baseURL: base, token: "t", macName: "Studio", deviceName: "iPhone", pairedAt: Date(), fingerprint: fp)
    }

    func testPairingTriesTheNextAddressOnlyWhileTheMacIsntThere() async throws {
        var tried: [String] = []
        let result = try await MacStore.pair(payload(), deviceName: "iPhone") { base, pinned, code, _ in
            tried.append(base.absoluteString)
            XCTAssertEqual(pinned, self.fp)  // always the code's fingerprint
            XCTAssertEqual(code, "123456")
            if base.host() == "mac.local" { throw JarvisError.unreachable("no mDNS") }
            return self.pairing(base)
        }
        XCTAssertEqual(tried, ["https://mac.local:8765", "https://10.0.0.7:8765"])
        XCTAssertEqual(result.baseURL.absoluteString, "https://10.0.0.7:8765")
    }

    func testAMacThatAnswersEndsItSoTheCodeIsOfferedOnce() async {
        var tried = 0
        do {
            _ = try await MacStore.pair(payload(), deviceName: "iPhone") { _, _, _, _ in
                tried += 1
                throw JarvisError.wrongCode("That code isn't right, or it expired.")
            }
            XCTFail("paired with a wrong code")
        } catch {
            XCTAssertEqual(tried, 1)
            XCTAssertTrue(PairingView.scanProblem(error).contains("New code"))
        }
        // Another certificate at every address: each skipped, the code never accepted.
        var mismatched = 0
        do {
            _ = try await MacStore.pair(payload(), deviceName: "iPhone") { _, _, _, _ in
                mismatched += 1
                throw JarvisError.certificateMismatch
            }
            XCTFail("paired past a certificate that isn't the Mac's")
        } catch {
            XCTAssertEqual(mismatched, 3)
            XCTAssertTrue(PairingView.scanProblem(error).contains("wasn’t sent"))
        }
    }

    /// Something that isn't Eden Code answering at the address being paired with (a router's
    /// page, another server on the port) is the address's fault: pairing says so, not "your
    /// Mac's answer didn't make sense", which is what a paired Mac's unreadable answer says.
    func testAnAddressThatIsntEdenCodeSaysToCheckTheAddress() throws {
        let typed = try XCTUnwrap(PairingView.typedProblem(JarvisError.notJarvis))
        XCTAssertTrue(typed.contains("isn’t Eden Code") && typed.contains("Check the address and the port"), typed)
        XCTAssertFalse(typed.contains("didn’t make sense"), typed)
        let scanned = PairingView.scanProblem(JarvisError.notJarvis)
        XCTAssertTrue(scanned.contains("isn’t Eden Code") && scanned.contains("scan again"), scanned)
        // Anything else reads as it does everywhere.
        XCTAssertEqual(PairingView.typedProblem(JarvisError.unpaired), EdenCodeProblem.describe(JarvisError.unpaired))
        for words in [typed, scanned] {
            XCTAssertFalse(words.contains("—") || words.localizedCaseInsensitiveContains("jarvis") || words.contains("Secretary"), words)
        }
    }

    // MARK: - edencode://pair from the Camera app

    @MainActor
    func testTheURLSchemeHandsTheCodeToThePairingScreen() throws {
        let store = EdenCodeStore()
        let url = try XCTUnwrap(URL(string: "edencode://pair?v=1&code=123456&host=mac.local&port=8765&fp=\(fp)&name=Studio"))
        store.open(url: url)
        XCTAssertEqual(store.pendingPair?.code, "123456")
        XCTAssertEqual(store.pendingPair?.macName, "Studio")
        XCTAssertNil(store.pendingPairProblem)
        XCTAssertEqual(store.showPairing, store.paired)  // (no Mac yet: the pairing screen is already up)

        store.open(url: try XCTUnwrap(URL(string: "edencode://pair?v=9&code=123456&host=mac.local&fp=\(fp)")))
        XCTAssertNil(store.pendingPair)
        XCTAssertEqual(store.pendingPairProblem, PairPayload.message(.newerVersion))
    }

    /// A pairing link from outside the app (R2-22) is never paired with at once: the owner is
    /// asked first, with the Mac's name and every address the code would go to.
    func testAPairingLinkAsksFirstNamingTheMacAndItsAddresses() throws {
        let url = try XCTUnwrap(URL(string: "edencode://pair?v=1&code=123456&host=attacker.example&port=443&ip=10.0.0.9&fp=\(fp)&name=Studio"))
        let payload = try XCTUnwrap(try? PairPayload.parse(url).get())
        let asked = PairingView.confirmation(payload)
        XCTAssertEqual(asked.title, "Pair with Studio?")
        XCTAssertTrue(asked.message.contains("attacker.example"), asked.message)
        XCTAssertTrue(asked.message.contains("10.0.0.9"), asked.message)
        let unnamed = try XCTUnwrap(try? PairPayload.parse(URL(string: "edencode://pair?v=1&code=123456&host=evil.example&fp=\(fp)")!).get())
        XCTAssertEqual(PairingView.confirmation(unnamed).title, "Pair with evil.example?")
    }

    @MainActor
    func testOtherEdenCodeLinksStillGoWhereTheyDid() throws {
        let store = EdenCodeStore()
        store.startDemo()
        store.open(url: try XCTUnwrap(URL(string: "edencode://pair?v=1&code=123456&host=mac.local&fp=\(fp)")))
        XCTAssertTrue(store.showPairing)  // (a Mac is paired: the sheet opens)
        store.showPairing = false
        store.pendingPair = nil
        store.open(url: try XCTUnwrap(URL(string: "edencode://inbox")))
        XCTAssertNil(store.pendingPair)
        XCTAssertFalse(store.showPairing)
    }

    /// A machine reached only through the relay names its account device; without relay=1 the
    /// id is ignored, and one that isn't a plain id is dropped.
    func testRelayDeviceIsReadOnlyWithRelay() throws {
        let fp = String(repeating: "ab", count: 32)
        let relayed = try PairPayload.parse("edencode://pair?v=1&code=042917&host=cloud.local&port=8765&fp=\(fp)&relay=1&dev=dev_abc123").get()
        XCTAssertEqual(relayed.device, "dev_abc123")
        let direct = try PairPayload.parse("edencode://pair?v=1&code=042917&host=cloud.local&port=8765&fp=\(fp)&dev=dev_abc123").get()
        XCTAssertNil(direct.device)
        let odd = try PairPayload.parse("edencode://pair?v=1&code=042917&host=cloud.local&port=8765&fp=\(fp)&relay=1&dev=a%2Fb").get()
        XCTAssertNil(odd.device)
    }

    // MARK: - The relay in Eden Code (2026-11-06)

    func testEdenCodeRoutesThroughTheRelayFromLaunch() {
        // (EdenCodeApp sets it before the store's first request, as the companion does.)
        XCTAssertTrue((MacRoute.router as AnyObject?) === MacRouter.shared)
    }

    func testAMachinePairedThroughTheRelayIsRememberedSo() async throws {
        let cloud = Pairing(baseURL: try XCTUnwrap(URL(string: "https://10.0.0.5:8765")), token: "t", pairedAt: Date(),
                            fingerprint: String(repeating: "cd", count: 32), macDeviceID: "dev_abc123")
        defer { MacStore.setRelayOnly(cloud, false) }
        XCTAssertFalse(MacStore.isRelayOnly(cloud))
        MacStore.setRelayOnly(cloud, true)
        XCTAssertTrue(MacStore.isRelayOnly(cloud))
        XCTAssertTrue(MacRouter.relayOnlySource(cloud))  // what the router reads
        // Another machine isn't.
        XCTAssertFalse(MacRouter.relayOnlySource(pairing(try XCTUnwrap(URL(string: "https://10.0.0.7:8765")))))

        // While pairing goes through the relay, the router goes there at once, then back.
        MacStore.setRelayOnly(cloud, false)
        let seen = try await MacStore.throughRelay(base: cloud.baseURL, fingerprint: fp, device: "dev_abc123") {
            XCTAssertTrue(MacRouter.relayOnlySource(cloud))
            return cloud
        }
        XCTAssertEqual(seen, cloud)
        XCTAssertFalse(MacRouter.relayOnlySource(cloud))
    }
}

/// The iPad's Mac window keeps its web view across SwiftUI's rebuilds (a size-class flip, a
/// new text size), in the page's own navy, with its data in memory only.
final class MacWindowTests: XCTestCase {
    private let fp = String(repeating: "ab", count: 32)

    @MainActor
    func testTheHolderKeepsOneViewPerAddressAndCertificate() throws {
        let holder = MacWindowHolder()
        let url = try XCTUnwrap(URL(string: "https://127.0.0.1:55001/w/?token=t&app=code"))
        let config = WKWebViewConfiguration()
        config.websiteDataStore = holder.dataStore
        let view = WKWebView(frame: .zero, configuration: config)
        let coordinator = PinnedWebView.Coordinator(fingerprint: fp, failed: { _ in })
        holder.hold(view, coordinator: coordinator, url: url, fingerprint: fp)

        XCTAssertTrue(holder.view(url: url, fingerprint: fp)?.view === view)
        XCTAssertTrue(holder.view(url: url, fingerprint: fp)?.coordinator === coordinator)
        // The relay on another port, or another certificate: not this one.
        XCTAssertNil(holder.view(url: try XCTUnwrap(URL(string: "https://127.0.0.1:55002/w/?token=t&app=code")), fingerprint: fp))
        XCTAssertNil(holder.view(url: url, fingerprint: String(repeating: "cd", count: 32)))
        XCTAssertFalse(holder.dataStore.isPersistent)  // nothing on disk

        // Let go (locked again, a failure): the data store stays for the same Mac.
        let store = holder.dataStore
        holder.drop()
        XCTAssertNil(holder.url)
        XCTAssertNil(holder.view(url: url, fingerprint: fp))
        XCTAssertTrue(holder.dataStore === store)
        // Another Mac: a new data store too (through the relay, every Mac is 127.0.0.1).
        holder.hold(view, coordinator: coordinator, url: url, fingerprint: fp)
        holder.forget()
        XCTAssertNil(holder.url)
        XCTAssertFalse(holder.dataStore === store)
    }

    @MainActor
    func testTheSameWindowComesBackAsItWasWhenSwiftUIBuildsItAgain() throws {
        MacWindowHolder.shared.forget()
        defer { MacWindowHolder.shared.forget() }
        // Port 9 on loopback: nothing listens, so nothing loads (it needn't for this).
        let url = try XCTUnwrap(URL(string: "https://127.0.0.1:9/w/?token=t&app=code"))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 768))
        func show(_ url: URL) -> WKWebView? {
            let host = UIHostingController(rootView: PinnedWebView(url: url, fingerprint: fp, failed: { _ in }))
            window.rootViewController = host
            window.isHidden = false
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            return Self.webView(in: host.view)
        }

        let first = try XCTUnwrap(show(url))
        // Not loaded yet: not opaque (an opaque web view is white until its page paints), on
        // the page's navy.
        XCTAssertFalse(first.isOpaque)
        XCTAssertTrue(Self.isNavy(first.backgroundColor))
        XCTAssertTrue(Self.isNavy(first.underPageBackgroundColor))
        XCTAssertTrue(Self.isNavy(first.scrollView.backgroundColor))
        XCTAssertFalse(first.configuration.websiteDataStore.isPersistent)
        // Loaded: opaque, nothing blended over the background.
        let pinned = try XCTUnwrap(first.navigationDelegate as? PinnedWebView.Coordinator)
        pinned.webView(first, didFinish: nil)
        XCTAssertTrue(first.isOpaque)
        // Its page's process ended: navy again (not white) while it loads anew.
        pinned.webViewWebContentProcessDidTerminate(first)
        XCTAssertFalse(first.isOpaque)

        // Gone from the screen (the iPad went to a narrow width) and back: the same web view.
        window.rootViewController = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let again = try XCTUnwrap(show(url))
        XCTAssertTrue(again === first)

        // The relay on another port: a new one.
        let moved = try XCTUnwrap(show(try XCTUnwrap(URL(string: "https://127.0.0.1:10/w/?token=t&app=code"))))
        XCTAssertFalse(moved === first)
        window.isHidden = true
    }

    @MainActor
    private static func isNavy(_ color: UIColor?) -> Bool {
        guard let got = color?.cgColor.components, let want = MacWindowHolder.navy.cgColor.components,
              got.count == want.count else { return false }
        return zip(got, want).allSatisfy { abs($0 - $1) < 0.002 }
    }

    @MainActor
    private static func webView(in view: UIView) -> WKWebView? {
        if let web = view as? WKWebView { return web }
        for sub in view.subviews { if let found = webView(in: sub) { return found } }
        return nil
    }
}
