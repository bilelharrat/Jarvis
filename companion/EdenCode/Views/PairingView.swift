import SwiftUI
import UIKit

/// Pair with a Mac. One scan: Scan QR code reads the code in Eden Code › On your phone on the
/// Mac (PairPayload: its addresses, the one-time code and the certificate's fingerprint, pinned
/// from the first request) and pairs. The same code opened from the Camera app arrives as
/// store.pendingPair. Typing stays as the fallback: the Mac's address, the certificate
/// fingerprint to compare with the Mac's Settings, then the six-digit code.
struct PairingView: View {
    var first: Bool
    @Environment(EdenCodeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// The address and code typed, kept by the store: a new text size builds every screen again.
    private var address: String {
        get { store.pairingDraft.address }
        nonmutating set { store.pairingDraft.address = newValue }
    }
    private var code: String {
        get { store.pairingDraft.code }
        nonmutating set { store.pairingDraft.code = newValue }
    }
    @State private var probed: (base: URL, fingerprint: String)?
    @State private var working = false
    @State private var problem: String?
    @State private var scanning = false
    @State private var pairingWith: String?  // the Mac's name while a scanned code pairs
    @State private var pairedWith: String?  // and once it has
    @State private var confirming: PairPayload?  // a code opened from a link, until the owner says yes
    @FocusState private var codeFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    EdenMark()
                        .stroke(style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .frame(width: 84, height: 84)
                        .background(LinearGradient(colors: [Color(UIColor(hex: 0x1F3B73)), Color(UIColor(hex: 0x0F1E3D))], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 22))
                        .shadow(color: .black.opacity(0.2), radius: 12, y: 8)
                    Text(first ? "Eden Code" : "Pair a Mac").font(.eden(size: 34, weight: .bold)).foregroundStyle(EdenTheme.ink)
                    Text("Carry on from your iPhone: your sessions, their changes and what waits on you, from Eden Code on your Mac.")
                        .font(.eden(size: 15)).foregroundStyle(EdenTheme.muted).multilineTextAlignment(.center)
                }
                .padding(.top, first ? 40 : 10)

                if let problem { ProblemBanner(text: problem) }

                if let pairedWith {
                    Label("Paired with \(pairedWith)", systemImage: "checkmark.circle.fill")
                        .font(.eden(size: 17, weight: .semibold))
                        .foregroundStyle(EdenTheme.checkGreen)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .edenCard(radius: 20)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityAddTraits(.updatesFrequently)
                } else if let pairingWith {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Pairing with \(pairingWith)…").font(.eden(size: 15, weight: .medium)).foregroundStyle(EdenTheme.ink)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .edenCard(radius: 20)
                } else {
                    VStack(spacing: 10) {
                        Button { scanning = true } label: {
                            Label("Scan QR code", systemImage: "qrcode.viewfinder")
                                .font(.eden(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity, minHeight: 50)
                        }
                        .buttonStyle(.glassProminent).tint(EdenTheme.accentFill)
                        .accessibilityHint("Scans the code in Eden Code › On your phone on your Mac")
                        Text("On your Mac, open Eden Code › On your phone (or Settings › iPhone › Pair the Eden Code app) and scan its code. Or type it below.")
                            .font(.eden(size: 13)).foregroundStyle(EdenTheme.muted).multilineTextAlignment(.center)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    step(1, "On your Mac, open Eden › Settings › iPhone & Watch and turn on “Let my phone connect”. In Eden Code › More › Open on my phone, turn on Eden Code on your phone.")
                    TextField("Mac address, like my-mac.local", text: Binding(get: { address }, set: { address = $0 }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.eden(size: 16))
                        .padding(12)
                        .background(EdenTheme.fill, in: .rect(cornerRadius: 12))
                        .onChange(of: address) { _, _ in probed = nil }
                    if let probed {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Compare with your Mac’s Settings › iPhone & Watch:").font(.eden(size: 13)).foregroundStyle(EdenTheme.muted)
                            Text(CertificatePin.short(probed.fingerprint)).font(.eden(size: 17, weight: .semibold, design: .monospaced)).foregroundStyle(EdenTheme.ink)
                        }
                        step(2, "Click Pair a phone on the Mac and type its six-digit code.")
                        TextField("123456", text: Binding(get: { code }, set: { code = $0 }))
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .font(.eden(size: 28, weight: .semibold, design: .monospaced))
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .background(EdenTheme.fill, in: .rect(cornerRadius: 12))
                            .focused($codeFocused)
                            .onChange(of: code) { _, new in
                                code = String(new.filter(\.isNumber).prefix(6))
                                if code.count == 6 { pair() }
                            }
                    }
                }
                .padding(16)
                .edenCard(radius: 20)

                Button {
                    probed == nil ? probe() : pair()
                } label: {
                    Group {
                        if working { ProgressView().tint(.white) } else { Text(probed == nil ? "Find my Mac" : "Pair") }
                    }
                    .font(.eden(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.glassProminent).tint(EdenTheme.accentFill)
                .disabled(working || address.trimmed.isEmpty || (probed != nil && code.count != 6))
                if first {
                    // For App Review and anyone without a Mac yet: sample sessions, clearly a demo,
                    // and nothing in it can reach a Mac.
                    VStack(spacing: 4) {
                        Button("Try a demo") { store.startDemo() }
                            .font(.eden(size: 16, weight: .semibold))
                            .accessibilityHint("Looks around with sample sessions. Nothing is sent to a Mac.")
                        Text("Sample sessions only. It never connects to a Mac.")
                            .font(.eden(size: 12)).foregroundStyle(EdenTheme.muted)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        // (VoiceOver hears what went wrong: the banner appears above the button it pressed.)
        .onChange(of: problem) { _, said in
            if let said { UIAccessibility.post(notification: .announcement, argument: said) }
        }
        .statusBarScrim()
        .background(EdenBackground())
        .animation(.spring(duration: 0.35), value: pairedWith)
        .fullScreenCover(isPresented: $scanning) {
            PairScanner { pair(scanned: $0) }
        }
        .alert(confirming.map { Self.confirmation($0).title } ?? "",
               isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
               presenting: confirming) { payload in
            Button("Pair") { confirming = nil; pair(scanned: payload) }
            Button("Cancel", role: .cancel) { confirming = nil }
        } message: { payload in
            Text(Self.confirmation(payload).message)
        }
        .onChange(of: store.pendingPair, initial: true) { _, _ in takePending() }
        .onChange(of: store.pendingPairProblem, initial: true) { _, _ in takePending() }
        .toolbar {
            if !first { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .onAppear {
            #if DEBUG
            if let server = EdenDebug.server, address.isEmpty {
                address = server
                probe()
            }
            #endif
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.eden(size: 13, weight: .bold)).foregroundStyle(.white)
                .frame(width: 22, height: 22).background(EdenTheme.accentFill, in: .circle)
            Text(text).font(.eden(size: 14)).foregroundStyle(EdenTheme.ink2)
        }
    }

    /// A code opened from the Camera app (edencode://pair?…).
    private func takePending() {
        if let message = store.pendingPairProblem {
            store.pendingPairProblem = nil
            problem = message
        }
        if let payload = store.pendingPair {
            store.pendingPair = nil
            // A link can come from anywhere (a message, a web page), not only the Mac's own code:
            // the owner says yes to the Mac and its address before anything is sent there.
            confirming = payload
        }
    }

    /// What the owner is asked before pairing with a code opened from outside the app: the
    /// Mac's name and every address it would be reached at.
    nonisolated static func confirmation(_ payload: PairPayload) -> (title: String, message: String) {
        let addresses = payload.candidates.compactMap(\.host).joined(separator: ", ")
        let place = addresses.isEmpty ? payload.host : addresses
        let relay = payload.device != nil ? " or through your Eden account" : ""
        return ("Pair with \(payload.label)?",
                "It’s reached at \(place)\(relay). Pair only with a code your own Mac shows in Eden Code › On your phone: whatever you pair with gets your prompts, files and terminal.")
    }

    /// Pairs with a scanned code: its fingerprint pinned, its addresses tried in turn, the
    /// code sent once. Success shows for a moment before the app moves on.
    private func pair(scanned payload: PairPayload) {
        guard !working else { return }
        working = true
        problem = nil
        pairingWith = payload.label
        Task {
            do {
                let pairing = try await MacStore.pair(payload, deviceName: "\(UIDevice.current.name) (Eden Code)")
                pairingWith = nil
                pairedWith = pairing.macName ?? payload.label
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                try? await Task.sleep(for: .seconds(1.2))
                working = false
                store.added(pairing)
                if !first { dismiss() }
                pairedWith = nil
            } catch {
                working = false
                pairingWith = nil
                #if DEBUG
                print("Eden Code pairing by QR failed: \(error)")  // (never in a Release build's log)
                #endif
                problem = Self.scanProblem(error)
            }
        }
    }

    nonisolated static func scanProblem(_ error: Error) -> String {
        switch error as? JarvisError {
        case .wrongCode(let message) where message.localizedCaseInsensitiveContains("too many"): message
        case .wrongCode, .rejected: "That code was used or has expired. Click New code on your Mac and scan again."
        case .certificateMismatch, .fingerprintRefused:
            "Something other than your Mac answered at its address, so the code wasn’t sent. Check you’re on the same Wi-Fi and scan again."
        case .unreachable, .timedOut, .connectionLost:
            "Can’t reach your Mac. Use the same Wi-Fi, or turn on Tailscale or sign in to your Eden account, then scan again."
        case .notJarvis:
            "Something answered at your Mac’s address, but it isn’t Eden Code. Check Eden Code is open on your Mac and scan again."
        default: EdenCodeProblem.describe(error) ?? "Something went wrong."
        }
    }

    /// What went wrong pairing with a typed address: one that answers but isn't Eden Code is
    /// the address's fault, not "an answer that didn't make sense" (EdenCodeProblem's words for
    /// a paired Mac's answer it can't read).
    nonisolated static func typedProblem(_ error: Error) -> String? {
        if (error as? JarvisError) == .notJarvis {
            return "Something answered at that address, but it isn’t Eden Code. Check the address and the port (usually 8765)."
        }
        return EdenCodeProblem.describe(error)
    }

    private func probe() {
        working = true
        problem = nil
        Task {
            do {
                probed = try await MacStore.probe(address: address)
                working = false
                codeFocused = true
                #if DEBUG
                if let debugCode = EdenDebug.code {
                    code = debugCode
                    pair()
                }
                #endif
            } catch {
                working = false
                problem = Self.typedProblem(error)
            }
        }
    }

    private func pair() {
        guard let probed, code.count == 6, !working else { return }
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                let pairing = try await MacStore.pair(base: probed.base, fingerprint: probed.fingerprint, code: code,
                                                      deviceName: "\(UIDevice.current.name) (Eden Code)")
                store.added(pairing)
                if !first { dismiss() }
            } catch {
                code = ""
                #if DEBUG
                print("Eden Code pairing failed: \(error)")
                #endif
                problem = Self.typedProblem(error)
            }
        }
    }
}
