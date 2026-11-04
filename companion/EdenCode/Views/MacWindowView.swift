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
    @State private var url: URL?
    @State private var problem: String?
    @State private var reload = 0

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
                            .buttonStyle(.borderedProminent)
                        Button("Use the iPad Layout") { store.useMacWindow = false }
                            .buttonStyle(.bordered)
                    }
                }
                .padding()
            } else if let url, let pairing = store.current, let fingerprint = pairing.fingerprint {
                PinnedWebView(url: url, fingerprint: fingerprint) { failure in problem = failure }
                    .id(reload)
                    .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
            } else {
                ProgressView("Opening Eden Code…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(UIColor(hex: 0x0E1220, alpha: 1)).ignoresSafeArea())
        .task(id: reload) { await locate() }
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
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await unlock() }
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
    private func locate() async {
        guard let pairing = store.current else { return }
        let base = await MacRoute.router?.base(for: pairing.baseURL) ?? pairing.baseURL
        var components = URLComponents(url: base.appending(path: "w/"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "token", value: pairing.token), URLQueryItem(name: "app", value: "code")]
        url = components?.url
        windowLog.info("window at \(base.host() ?? "", privacy: .public):\(base.port ?? -1)")
    }
}

/// A web view that trusts exactly one certificate (the machine's, pinned when it was paired),
/// whatever name it's reached by (its address, or the relay's local end), keeps no data after
/// it closes, and opens other sites' links in Safari.
struct PinnedWebView: UIViewRepresentable {
    let url: URL
    let fingerprint: String
    let failed: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(fingerprint: fingerprint, failed: failed) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.bounces = false
        #if DEBUG
        view.isInspectable = true
        #endif
        context.coordinator.home = url
        view.load(URLRequest(url: url))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let fingerprint: String
        let failed: (String) -> Void
        var home: URL?

        /// The same machine as `home`: its host (any case) and port.
        static func sameMachine(host: String, port: Int, home: URL) -> Bool {
            host.caseInsensitiveCompare(home.host() ?? "") == .orderedSame && port == (home.port ?? 443)
        }

        init(fingerprint: String, failed: @escaping (String) -> Void) {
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
            if ["http", "https", "mailto"].contains(url.scheme ?? "") {
                await UIApplication.shared.open(url)
            }
            return .cancel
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
            if nsError.code != NSURLErrorCancelled { failed(error.localizedDescription) }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if let home { webView.load(URLRequest(url: home)) }
        }

        // A page's window.open (a link with target=_blank): Safari.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { Task { @MainActor in await UIApplication.shared.open(url) } }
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
