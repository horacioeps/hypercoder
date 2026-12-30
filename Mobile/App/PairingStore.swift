import Foundation
import Security

/// The key of the Mac, in the Keychain of this device: it never leaves it, not even in a backup.
enum PairingStore {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "mac", kSecAttrAccount as String: "pairing"]

    static func load() -> PhonePairing? {
        #if DEBUG
        // To try it in the simulator, which has no camera.
        if let c = ProcessInfo.processInfo.environment["HYPERCODER_PAIR"] { return PhonePairing(code: c) }
        #endif
        var out: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(PhonePairing.self, from: d)
    }

    @discardableResult
    static func save(_ p: PhonePairing?) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HYPERCODER_PAIR"] != nil { return true }
        #endif
        SecItemDelete(query as CFDictionary)
        guard let p else { return true }
        guard let d = try? JSONEncoder().encode(p) else { return false }
        return SecItemAdd(query.merging([kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}
