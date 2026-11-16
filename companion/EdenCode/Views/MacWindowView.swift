import SwiftUI
import UIKit
import WebKit
import os

private let windowLog = Logger(subsystem: "com.askeden.jarvis.edencode", category: "window")

/// The iPad's Eden Code: the Mac's own Eden Code window (the owner's ask, 2026-11-04: "pixel for
/// pixel the same as the macOS app"), the very page and live connection the Mac app shows,
/// from the Mac (or the cloud server) it's paired with: features/code_window_remote.py serves it
/// on the companion's server, for this device's token only. Loaded in a web view pinned to the
/// machine's certificate, as every call this app makes, and through the encrypted relay when
/// the machine can't be reached directly. Face ID first, once each time the app opens it.
///
/// A machine that doesn't serve the window (an older Eden Code) shows the iPad's own layout
/// (IPadHome) instead, and so does the demo.
struct MacWindowView: View {
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var url: URL?
    @State private var problem: String?
    /// Asks where the window is again: Try Again, back in front, the page's process ended.
    @State private var reload = 0
    /// The page hasn't painted yet: a spinner over the navy (through the relay it can take seconds).
    @State private var pageLoading = true

    /// What the page's address depends on: the asks above, and the Mac in use.
    private struct Locating: Equatable {
        var reload: Int
        var pairing: Pairing?
    }

    var body: some View {
        Group {
            if !store.windowUnlocked {
                locked
            } else if let problem {
                VStack(spacing: 14) {
                    ContentUnavailableView("Can’t Open Eden Code", systemImage: "macwindow", description: Text(problem))
                        .environment(\.colorScheme, .dark)
                    HStack {
                        Button("Try Again") { self.problem = nil; url = nil; reload += 1 }
                            .buttonStyle(.borderedProminent).tint(EdenTheme.accentFill)
                        Button("Use the iPad Layout") { store.useMacWindow = false }
                            .buttonStyle(.bordered)
                    }
                }
                .padding()
            } else if let url = url ?? MacWindowHolder.shared.url, let pairing = store.current, let fingerprint = pairing.fingerprint {
                // (the page already open, when SwiftUI built this view again, until locate() has said)
                PinnedWebView(url: url, fingerprint: fingerprint, failed: { failure in
                    MacWindowHolder.shared.drop()
                    problem = failure
                }, relocate: {
                    reload += 1
                }, loading: { pageLoading = $0 })
                    .id(url)
                    .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
                    .overlay {
                        if pageLoading {
                            ProgressView("Opening Eden Code…")
                                .tint(.white)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .allowsHitTesting(false)
                        }
                    }
            } else {
                ProgressView("Opening Eden Code…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(MacWindowHolder.navy).ignoresSafeArea())
        .task(id: Locating(reload: reload, pairing: store.current)) { await locate() }
        .onChange(of: store.current) { url = nil }
        // Back in front: the relay may listen on another port now (iOS can take its listener
        // away in the background), or the network changed. The page moves only when its
        // address did.
        .onChange(of: phase) { _, phase in
            if phase == .active { reload += 1 }
        }
        // Counted: when SwiftUI builds the window again (a new text size) the new one appears
        // before the old one goes, and the home poll mustn't come back with the window on screen.
        .onAppear {
            MacWindowHolder.shared.shown += 1
            store.macWindowVisible = true
        }
        .onDisappear {
            MacWindowHolder.shared.shown = max(0, MacWindowHolder.shared.shown - 1)
            store.macWindowVisible = MacWindowHolder.shared.shown > 0
        }
    }

    private var locked: some View {
        VStack(spacing: 16) {
            EdenMarkTile(size: 64, mark: 32, radius: 32, line: 1.6)
            Text("Eden Code on \(store.current?.macLabel ?? "your Mac")").font(.eden(size: 20, weight: .semibold)).foregroundStyle(.white)
            Text("Unlock to open its window here.").font(.eden(size: 15)).foregroundStyle(.white.opacity(0.7))
            Button {
                Task { await unlock() }
            } label: {
                Label("Unlock with Face ID", systemImage: "faceid").padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent).tint(EdenTheme.accentFill)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await unlock() }
        .onAppear { MacWindowHolder.shared.drop() }  // locked again: the page opens anew after Face ID
    }

    private func unlock() async {
        guard !store.windowUnlocked else { return }
        #if DEBUG && targetEnvironment(simulator)
        if EdenDebug.skipUnlock { store.windowUnlocked = true; return }  // (tests: the simulator's passcode isn't ours)
        #endif
        if await OwnerCheck.confirm("Open Eden Code’s window from \(store.current?.macLabel ?? "your Mac")") {
            store.windowUnlocked = true
        }
    }

    /// Where the window is: the machine's own address, or the relay's way to it right now.
    /// The same address as before leaves the page as it is.
    private func locate() async {
        let store = self.store
        guard let pairing = store.current else { return }
        let base = await MacRoute.router?.base(for: pairing.baseURL) ?? pairing.baseURL
        guard !Task.isCancelled, store.current == pairing else { return }  // another Mac meanwhile: its own locate is on its way
        var components = URLComponents(url: base.appending(path: "w/"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "token", value: pairing.token), URLQueryItem(name: "app", value: "code")]
        guard let found = components?.url, found != url else { return }
        url = found
        windowLog.info("window at \(base.host() ?? "", privacy: .public):\(base.port ?? -1)")
    }
}

/// The window's web view, kept while the app runs. SwiftUI builds MacWindowView again on a
/// size-class change (Split View, Slide Over, a Stage Manager resize), a new text size, or the
/// iPad layout and back, and a new web view would load the whole page again: the same address
/// and certificate get the same web view, as it was, its live connection and all. Anything else
/// (another Mac, a pairing made again, the relay on a new port) gets a new one. Let go when the
/// Mac in use changes or goes, when the window locks again, and when the page fails (a
/// certificate that changed, an error), so Try Again starts afresh.
@MainActor
final class MacWindowHolder {
    static let shared = MacWindowHolder()

    /// The page's own navy, behind and around it.
    static let navy = UIColor(hex: 0x0E1220, alpha: 1)

    private struct Kept {
        var view: WKWebView
        var coordinator: PinnedWebView.Coordinator
        var url: URL
        var fingerprint: String
    }

    private var kept: Kept?
    private var store: WKWebsiteDataStore?
    /// How many MacWindowViews are on screen (for a moment two, while SwiftUI swaps them).
    var shown = 0

    /// Every window's data (the page's files, its cookie), in memory only, never on disk:
    /// one store while the app runs, so a new web view for the same Mac (after a failure, or the
    /// relay on a new port) finds the page's files already there. A new one for another Mac.
    var dataStore: WKWebsiteDataStore {
        if let store { return store }
        let made = WKWebsiteDataStore.nonPersistent()
        store = made
        return made
    }

    /// The address of the page kept, if any.
    var url: URL? { kept?.url }

    /// The web view kept for this address and certificate, and its coordinator (the pin).
    func view(url: URL, fingerprint: String) -> (view: WKWebView, coordinator: PinnedWebView.Coordinator)? {
        guard let kept, kept.url == url, kept.fingerprint == fingerprint else { return nil }
        return (kept.view, kept.coordinator)
    }

    /// Keeps this one (and lets any other go). The coordinator is kept with it: the web view
    /// holds its delegate weakly, and the pin has to stand while the view is off screen too.
    func hold(_ view: WKWebView, coordinator: PinnedWebView.Coordinator, url: URL, fingerprint: String) {
        kept = Kept(view: view, coordinator: coordinator, url: url, fingerprint: fingerprint)
    }

    /// Lets the page go: it closes, with its live connection, once it's off screen.
    func drop() {
        kept = nil
    }

    /// Lets the page go, and its data with it: another Mac is next (through the relay every Mac
    /// is 127.0.0.1, and a cookie doesn't care which port).
    func forget() {
        kept = nil
        store = nil
    }
}

/// A web view that trusts exactly one certificate (the machine's, pinned when it was paired),
/// whatever name it's reached by (its address, or the relay's local end), keeps its data in
/// memory only (MacWindowHolder), and opens other sites' links in Safari.
struct PinnedWebView: UIViewRepresentable {
    let url: URL
    let fingerprint: String
    let failed: @MainActor (String) -> Void
    /// Asks where the window is again (after its page's process ended).
    var relocate: @MainActor () -> Void = {}
    /// Whether the page is still loading (until it has painted itself).
    var loading: @MainActor (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(fingerprint: fingerprint, failed: failed) }

    func makeUIView(context: Context) -> WKWebView {
        let holder = MacWindowHolder.shared
        // The page this window already shows (SwiftUI built the view again): as it was.
        if let kept = holder.view(url: url, fingerprint: fingerprint) {
            kept.coordinator.failed = failed
            kept.coordinator.relocate = relocate
            kept.coordinator.loading = loading
            let stillLoading = kept.view.isLoading
            Task { @MainActor in loading(stillLoading) }
            return kept.view
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = holder.dataStore
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        // The page's own navy under and around it. Not opaque until the page has loaded: an
        // opaque web view is white until then (WebKit paints its own white page, whatever
        // the colors here), and through the relay that can take seconds. Opaque from then on
        // (the Coordinator), with nothing to blend over the background.
        view.isOpaque = false
        view.backgroundColor = MacWindowHolder.navy
        view.underPageBackgroundColor = MacWindowHolder.navy
        view.scrollView.backgroundColor = MacWindowHolder.navy
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.bounces = false
        #if DEBUG
        view.isInspectable = true
        #endif
        context.coordinator.home = url
        context.coordinator.relocate = relocate
        context.coordinator.loading = loading
        Task { @MainActor in loading(true) }
        holder.hold(view, coordinator: context.coordinator, url: url, fingerprint: fingerprint)
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let fingerprint: String
        /// The window on screen now (SwiftUI may have built it again since this was made).
        var failed: @MainActor (String) -> Void
        var relocate: @MainActor () -> Void = {}
        var loading: @MainActor (Bool) -> Void = { _ in }
        var home: URL?

        /// The same machine as `home`: its host (any case) and port.
        static func sameMachine(host: String, port: Int, home: URL) -> Bool {
            host.caseInsensitiveCompare(home.host() ?? "") == .orderedSame && port == (home.port ?? 443)
        }

        init(fingerprint: String, failed: @escaping @MainActor (String) -> Void) {
            self.fingerprint = fingerprint
            self.failed = failed
        }

        func webView(_ webView: WKWebView, respondTo challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                  let trust = challenge.protectionSpace.serverTrust else { return (.performDefaultHandling, nil) }
            // Only the machine itself is pinned; any other site the page loads from (Google
            // Fonts) is checked the usual way, by its certificate authority.
            guard let home, Self.sameMachine(host: challenge.protectionSpace.host, port: challenge.protectionSpace.port, home: home) else {
                return (.performDefaultHandling, nil)
            }
            let presented = CertificatePin.leaf(of: trust).map { CertificatePin.fingerprint(of: $0) }
            guard CertificatePin.accepts(presented: presented, pinned: fingerprint) else {
                failed("This isn’t the machine you paired with (its certificate changed). Pair again.")
                return (.cancelAuthenticationChallenge, nil)
            }
            return (.useCredential, URLCredential(trust: trust))
        }

        /// Only the machine's own pages here; another site's link opens in Safari.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url, let home else { return .allow }
            windowLog.info("nav \(url.scheme ?? "", privacy: .public)://\(url.host() ?? "", privacy: .public):\(url.port ?? -1) \(url.path(), privacy: .public) main=\(action.targetFrame?.isMainFrame ?? false)")
            // The machine's own pages stay here
            // (WebKit lowercases a name like MacBook-Air.local, so names compare without case).
            if Self.sameMachine(host: url.host() ?? "", port: url.port ?? 443, home: home) { return .allow }
            if Self.opensOutside(url) {
                await UIApplication.shared.open(url)
            }
            return .cancel
        }

        /// What the page may open outside the app: web pages and mail, nothing else (no other
        /// app's scheme, no install prompt), whether by a link or by window.open.
        nonisolated static func opensOutside(_ url: URL) -> Bool {
            ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "")
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
            if let http = response.response as? HTTPURLResponse {
                windowLog.info("resp \(http.statusCode) \(http.url?.path() ?? "", privacy: .public) main=\(response.isForMainFrame)")
            }
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
                switch http.statusCode {
                case 401: failed("Your Mac doesn’t know this iPad any more. Pair again.")
                case 403: failed("Eden Code’s window on your devices is turned off in Eden Code settings on your Mac.")
                case 404: failed("This Eden Code doesn’t serve its window to the iPad yet. Update Eden Code on your Mac, or use the iPad layout.")
                default: failed("Your Mac answered with an error (\(http.statusCode)).")
                }
                return .cancel
            }
            return .allow
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsError = error as NSError
            windowLog.error("fail \(nsError.domain, privacy: .public) \(nsError.code) \(nsError.localizedDescription, privacy: .public)")
            if nsError.code != NSURLErrorCancelled {
                loading(false)
                failed(error.localizedDescription)
            }
        }

        /// The page has loaded (and painted itself): opaque from now on.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.isOpaque = true
            loading(false)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            webView.isOpaque = false  // (navy again, not white, while it loads anew)
            loading(true)
            if let home { webView.load(URLRequest(url: home)) }
            relocate()  // (the relay may be on another port by now: then a new page there)
        }

        // A page's window.open (a link with target=_blank): Safari.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, Self.opensOutside(url) { Task { @MainActor in await UIApplication.shared.open(url) } }
            return nil
        }

        // The page's alert, confirm and prompt (the window uses confirm for risky actions).
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
            await present(message, buttons: [("OK", true)])
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
            await present(message, buttons: [("Cancel", false), ("OK", true)])
        }

        @MainActor private func present(_ message: String, buttons: [(String, Bool)]) async -> Bool {
            await withCheckedContinuation { done in
                let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
                for (title, value) in buttons {
                    alert.addAction(UIAlertAction(title: title, style: value ? .default : .cancel) { _ in done.resume(returning: value) })
                }
                guard let top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else {
                    done.resume(returning: false)
                    return
                }
                var presenter = top
                while let next = presenter.presentedViewController { presenter = next }
                presenter.present(alert, animated: true)
            }
        }
    }
}
