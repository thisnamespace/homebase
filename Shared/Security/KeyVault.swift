import Foundation
import InglenookCore
import LocalAuthentication
import Security

enum KeyVaultError: LocalizedError {
    case noPasscode
    case cancelled
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .noPasscode: "Inglenook needs a device passcode and Face ID or Touch ID to protect your data."
        case .cancelled: "Unlock was cancelled."
        case .keychain(let status): "The Keychain refused the key (\(status))."
        }
    }
}

/// Holds the vault key in the Keychain. The item can only be read after Face ID, Touch ID or the
/// device passcode, only on this device, and never goes into backups or iCloud Keychain.
struct KeyVault {
    private let service = "com.thisnamespace.inglenook"
    private let account = "vault-key"

    /// Asks for Face ID or Touch ID (passcode as fallback), then returns the vault key, creating it on first run.
    func unlock(reason: String) async throws -> Data {
        let context = LAContext()
        context.localizedFallbackTitle = "Use Passcode"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw KeyVaultError.noPasscode
        }
        do {
            _ = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            throw KeyVaultError.cancelled
        }
        // Reusing the evaluated context means the Keychain doesn't ask a second time.
        if let key = try read(context: context) { return key }
        return try create()
    }

    private func read(context: LAContext) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecUseAuthenticationContext as String: context
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query.withDataProtectionKeychain() as CFDictionary, &item)
        switch status {
        case errSecSuccess: return item as? Data
        case errSecItemNotFound: return nil
        case errSecUserCanceled: throw KeyVaultError.cancelled
        default: throw KeyVaultError.keychain(status)
        }
    }

    private func create() throws -> Data {
        var error: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
            [.biometryAny, .or, .devicePasscode],
            &error
        ) else {
            throw KeyVaultError.noPasscode
        }
        let key = VaultCrypto.newKey()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessControl as String: access,
            kSecAttrSynchronizable as String: false,
            kSecValueData as String: key
        ]
        let status = SecItemAdd(attributes.withDataProtectionKeychain() as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeyVaultError.keychain(status) }
        return key
    }
}

/// Where API keys for cloud brains were kept before they moved into the vault (`Vault.brainKeys`).
/// The Keychain gave them up whenever the device was unlocked; the vault needs Inglenook's own
/// unlock. `AppModel` reads this once after an update, moves each key across and empties it.
struct APIKeyStore {
    private let service = "com.thisnamespace.inglenook.brain"

    func key(for kind: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind,
            kSecReturnData as String: true
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query.withDataProtectionKeychain() as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func set(_ value: String?, for kind: String) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind
        ]
        SecItemDelete(match.withDataProtectionKeychain() as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var attributes = match
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        attributes[kSecAttrSynchronizable as String] = false
        attributes[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(attributes.withDataProtectionKeychain() as CFDictionary, nil)
    }

    func deleteAll() {
        let all: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(all.withDataProtectionKeychain() as CFDictionary)
    }
}

private extension Dictionary where Key == String, Value == Any {
    /// On macOS, Face ID and Touch ID protected items need the iOS-style data protection keychain.
    func withDataProtectionKeychain() -> [String: Any] {
        #if os(macOS)
        var copy = self
        copy[kSecUseDataProtectionKeychain as String] = true
        return copy
        #else
        return self
        #endif
    }
}
