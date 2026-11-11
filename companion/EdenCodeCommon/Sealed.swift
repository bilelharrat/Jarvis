import CryptoKit
import Foundation

// Shared by the Eden Code app (which keeps the keys), its widgets (the Live Activity opens a
// session's words with them) and its notification extension (a notification's).

/// Words Eden Code on the Mac sealed for this iPhone (its push.seal): a session's title, the
/// step as it is, the ask's own line, the command it asks to run. Apple's push service, and
/// askeden.com when a push goes through the account, carry only ciphertext.
///
/// ChaCha20-Poly1305 with a key the Mac and this phone derive on their own, never sent: HKDF-
/// SHA256 of the SHA-256 (as hex) of this phone's device token for that Mac, which the phone
/// keeps and the Mac knows only the hash of. The box is base64 of nonce, ciphertext and tag
/// (CryptoKit's combined form).
enum Sealed {
    static let salt = Data("eden-code-lock-screen-v1".utf8)
    static let info = Data("seal".utf8)
    /// The keys, in the Keychain's shared group (the widgets and the extension read them).
    static let account = "edencode.seal.v1"

    /// The key for one pairing, from its device token.
    static func key(token: String) -> SymmetricKey {
        key(tokenHash: SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined())
    }

    /// From the token's SHA-256 as the Mac keeps it (lowercase hex).
    static func key(tokenHash: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(tokenHash.utf8)), salt: salt, info: info, outputByteCount: 32)
    }

    /// The words in `sealed`, opened with whichever key fits; nil when none does (another
    /// phone's, a Mac paired again since, or no keys here yet).
    static func open(_ sealed: String, keys: [SymmetricKey]) -> [String: String]? {
        guard let data = Data(base64Encoded: sealed), let box = try? ChaChaPoly.SealedBox(combined: data) else { return nil }
        for key in keys {
            guard let plain = try? ChaChaPoly.open(box, using: key) else { continue }
            return try? JSONDecoder().decode([String: String].self, from: plain)
        }
        return nil
    }

    static func open(_ sealed: String) -> [String: String]? { open(sealed, keys: keys()) }

    /// The keys kept for this iPhone's Macs.
    static func keys() -> [SymmetricKey] {
        guard let data = Keychain.read(account), let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return list.compactMap { Data(base64Encoded: $0).map(SymmetricKey.init(data:)) }
    }

    /// Keeps one key for each pairing's token (the app, whenever its Macs change): only
    /// when they changed, so the Keychain is written once.
    static func keep(tokens: [String]) {
        let list = tokens.map { key(token: $0).withUnsafeBytes { Data($0).base64EncodedString() } }
        if list.isEmpty {
            if Keychain.read(account) != nil { Keychain.remove(account) }
            return
        }
        guard let data = try? JSONEncoder().encode(list), Keychain.read(account) != data else { return }
        try? Keychain.write(data, account: account)
    }
}

extension JarvisActivityAttributes.ContentState {
    /// The owner's words for this card: in plain from the app itself, else opened from the
    /// push's sealed box; nil when there are none here (the Mac's own words show instead).
    func ownWords(keys: () -> [SymmetricKey] = Sealed.keys) -> Words? {
        if let words, !words.isEmpty { return words }
        guard let sealed, let found = Sealed.open(sealed, keys: keys()) else { return nil }
        let words = Words(title: found["t"] ?? "", step: found["s"] ?? "", question: found["q"] ?? "", command: found["c"] ?? "")
        return words.isEmpty ? nil : words
    }
}

#if canImport(UserNotifications)
import UserNotifications

/// A notification from Eden Code's Mac with the owner's words sealed in it (eden_code.sealed:
/// "title", "body"): the words opened take the Mac's own words' place. The notification
/// extension does this as each push arrives.
enum SealedNotification {
    static func apply(to content: UNMutableNotificationContent, keys: () -> [SymmetricKey] = Sealed.keys) {
        guard let payload = content.userInfo["eden_code"] as? [String: Any], let sealed = payload["sealed"] as? String,
              let words = Sealed.open(sealed, keys: keys()) else { return }
        if let title = words["title"], !title.isEmpty { content.title = title }
        if let body = words["body"], !body.isEmpty { content.body = body }
    }
}
#endif
