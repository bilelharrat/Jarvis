import Foundation

/// The Macs this iPhone's Eden Code is paired with, each with its own device token, and the
/// one in use. Eden Code pairs on its own (its own six-digit code, its own token), so the
/// Mac lists it as a device of its own and its pushes go to this app, never the companion's.
/// The list lives only in the Keychain, as the companion's pairing does (Shared/PairingStore:
/// the same Keychain wrapper, under Eden Code's own item, never the companion's "pairing.v1").
enum MacStore {
    static let account = "edencode.macs.v1"
    static let most = 8
    private static let currentKey = "edencode.currentMac"

    /// Every Mac paired, in the order they were paired (the first is the first one); none when
    /// the Keychain can't be read now (loadChecked tells the two apart).
    static func load() -> [Pairing] {
        loadChecked() ?? []
    }

    /// Every Mac paired, or nil when the Keychain couldn't be read (the app woken before the
    /// first unlock after a restart): not the same as none, and never saved over.
    static func loadChecked() -> [Pairing]? {
        switch read(account) {
        case .success(nil): return []
        case .success(let data?): return (try? JSONDecoder().decode([Pairing].self, from: data)) ?? []
        case .failure: return nil
        }
    }

    /// How the Keychain is read and written (nil: the item removed); the tests put their own
    /// (an unsigned test build has no Keychain to write to).
    nonisolated(unsafe) static var read: (String) -> Result<Data?, Keychain.Failure> = { Keychain.lookup($0) }
    nonisolated(unsafe) static var write: (Data?, String) -> Void = { data, account in
        if let data { try? Keychain.write(data, account: account) } else { Keychain.remove(account) }
    }

    // MARK: - Removed, and still to be told

    static let unregisterAccount = "edencode.unregister.v1"

    /// Macs removed here that haven't yet heard to stop sending this iPhone notifications
    /// (asleep when it was removed): told again until they do. Kept in the Keychain, as the
    /// pairings are (their tokens are what the Mac knows this iPhone by).
    static var unregistering: [Pairing] {
        get {
            guard case .success(let data?) = read(unregisterAccount) else { return [] }
            return (try? JSONDecoder().decode([Pairing].self, from: data)) ?? []
        }
        set {
            if newValue.isEmpty {
                write(nil, unregisterAccount)
            } else if let data = try? JSONEncoder().encode(Array(newValue.suffix(most))) {
                write(data, unregisterAccount)
            }
        }
    }

    static func save(_ macs: [Pairing]) {
        if macs.isEmpty {
            write(nil, account)
        } else if let data = try? JSONEncoder().encode(Array(macs.prefix(most))) {
            write(data, account)
        }
        // A machine no longer paired isn't remembered as reached through the relay either.
        let kept = Set(macs.prefix(most).map(key))
        if !relayOnlyKeys.isSubset(of: kept) { relayOnlyKeys = relayOnlyKeys.intersection(kept) }
    }

    // MARK: - Reached only through the relay

    private static let relayOnlyKey = "edencode.relayOnly"

    /// Whether this machine was paired through the relay because none of its addresses answered
    /// (Eden Code on a cloud server, no open port): the router never knocks on its address
    /// (MacRouter.relayOnlySource), the relay is its way. Kept by key (its fingerprint) in the
    /// app's defaults, as the one in use is.
    static func isRelayOnly(_ pairing: Pairing) -> Bool {
        relayOnlyKeys.contains(key(pairing))
    }

    static func setRelayOnly(_ pairing: Pairing, _ relayOnly: Bool) {
        var keys = relayOnlyKeys
        if relayOnly { keys.insert(key(pairing)) } else { keys.remove(key(pairing)) }
        if keys != relayOnlyKeys { relayOnlyKeys = keys }
    }

    private static var relayOnlyKeys: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: relayOnlyKey) ?? []) }
        set {
            if newValue.isEmpty {
                UserDefaults.standard.removeObject(forKey: relayOnlyKey)
            } else {
                UserDefaults.standard.set(newValue.sorted(), forKey: relayOnlyKey)
            }
        }
    }

    /// A Mac paired again (the same certificate) replaces its old pairing; a new one is added.
    static func adding(_ pairing: Pairing, to macs: [Pairing]) -> [Pairing] {
        var list = macs
        if let index = list.firstIndex(where: { PairingStore.same($0, pairing) }) {
            list[index] = pairing
        } else {
            list.append(pairing)
        }
        return Array(list.suffix(most))
    }

    static func removing(_ pairing: Pairing, from macs: [Pairing]) -> [Pairing] {
        macs.filter { !PairingStore.same($0, pairing) }
    }

    /// The one in use: its fingerprint (else its address), kept in the app's defaults.
    static var currentID: String? {
        get { UserDefaults.standard.string(forKey: currentKey) }
        set { UserDefaults.standard.set(newValue, forKey: currentKey) }
    }

    static func key(_ pairing: Pairing) -> String {
        pairing.fingerprint.flatMap(CertificatePin.normalize) ?? pairing.baseURL.absoluteString
    }

    static func current(in macs: [Pairing]) -> Pairing? {
        macs.first { key($0) == currentID } ?? macs.first
    }

    /// Step one of pairing: the Mac's address and its certificate's fingerprint (trust on
    /// first use: nothing is sent), for the owner to compare with the Mac's Settings.
    static func probe(address: String) async throws -> (base: URL, fingerprint: String) {
        guard let base = MacAddress.normalize(address) else { throw JarvisError.invalidAddress }
        let fingerprint = try await JarvisAPI.probeFingerprint(at: base)
        return (base, CertificatePin.normalize(fingerprint) ?? fingerprint)
    }

    /// Step two: the six-digit code for this app's own token, over the pinned connection, and
    /// which account device the Mac is (what the relay connects to when away from home).
    static func pair(base: URL, fingerprint: String, code: String, deviceName: String) async throws -> Pairing {
        let api = JarvisAPI(baseURL: base, token: nil, fingerprint: fingerprint)
        let result = try await api.pair(code: code, deviceName: deviceName)
        var pairing = Pairing(baseURL: base, token: result.token, macName: result.macName, deviceName: deviceName,
                              pairedAt: Date(), fingerprint: fingerprint)
        if let state = try? await pairing.api.state() {
            pairing.macDeviceID = state.accountDeviceID
        }
        setRelayOnly(pairing, false)  // (through the relay, pair(_:) says so once this returns)
        return pairing
    }

    /// Pairing from the Mac's QR code (PairPayload): no probe and nothing to compare by eye,
    /// the fingerprint in the code is pinned from the first byte. Its addresses are tried in
    /// order (.local, the LAN IPv4, Tailscale) while one can't be reached or presents another
    /// certificate; a Mac that answers (a wrong or expired code, say) ends it, so the code is
    /// never offered twice.
    static func pair(_ payload: PairPayload, deviceName: String,
                     attempt: (URL, String, String, String) async throws -> Pairing = { try await pair(base: $0, fingerprint: $1, code: $2, deviceName: $3) }) async throws -> Pairing {
        var last: Error = JarvisError.invalidAddress
        for base in payload.candidates {
            do {
                return try await attempt(base, payload.fingerprint, payload.code, deviceName)
            } catch {
                last = error
                guard tryNext(after: error) else { throw error }
            }
        }
        // No address answered: through the encrypted relay, when the code names the machine's
        // account device (Eden Code on a cloud server). The same pinned TLS end to end.
        if let device = payload.device, let base = payload.candidates.first {
            guard AccountKeychain.load() != nil else {
                throw JarvisError.unreachable("This machine is reached through your Eden account. Sign in to your Eden account in the Eden app first, then scan again.")
            }
            var pairing = try await throughRelay(base: base, fingerprint: payload.fingerprint, device: device) {
                try await attempt(base, payload.fingerprint, payload.code, deviceName)
            }
            if pairing.macDeviceID?.isEmpty ?? true { pairing.macDeviceID = device }
            // None of its addresses answered: from now on the relay at once, no knock first.
            setRelayOnly(pairing, true)
            return pairing
        }
        throw last
    }

    /// Runs `work` with the relay pointed at this machine (the pairing isn't saved yet, so the
    /// router can't know it), straight through the relay (no address of it answered), then
    /// back at the Mac in use.
    static func throughRelay(base: URL, fingerprint: String, device: String, _ work: () async throws -> Pairing) async throws -> Pairing {
        let previous = MacRouter.pairingSource
        let previousRelayOnly = MacRouter.relayOnlySource
        let provisional = Pairing(baseURL: base, token: "", pairedAt: Date(), fingerprint: fingerprint, macDeviceID: device)
        MacRouter.pairingSource = { provisional }
        MacRouter.relayOnlySource = { _ in true }
        await MacRouter.shared.reload()
        do {
            let pairing = try await work()
            MacRouter.pairingSource = previous
            MacRouter.relayOnlySource = previousRelayOnly
            await MacRouter.shared.reload()
            return pairing
        } catch {
            MacRouter.pairingSource = previous
            MacRouter.relayOnlySource = previousRelayOnly
            await MacRouter.shared.reload()
            throw error
        }
    }

    /// Whether the next address is worth a try: this one wasn't the Mac (or wasn't reachable).
    static func tryNext(after error: Error) -> Bool {
        switch error as? JarvisError {
        case .unreachable, .connectionLost, .timedOut, .certificateMismatch, .fingerprintRefused, .notEncrypted, .notJarvis, .unsupported: true
        case .none: error is URLError
        default: false
        }
    }
}
