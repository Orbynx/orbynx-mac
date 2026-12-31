import Foundation
import Security

/// Minimal wrapper around the Keychain for storing secret blobs as
/// generic-password items keyed by `service` + `account`.
///
/// Items in the data-protection keychain are accessible only on this device
/// after first unlock (never synced to iCloud or migrated in backups).
nonisolated struct KeychainStore: Sendable {
    /// Where items are kept. Decided when the app is built, never while it runs:
    /// falling back to the login keychain would weaken the storage unseen.
    enum Keychain: CaseIterable, Sendable {
        /// Needs an app that is signed with a team of Apple.
        case dataProtection
        /// For the free build (`scripts/free-build.sh`), which has no team. Encrypted
        /// with the user's login password, and never synced, but a backup or
        /// Migration Assistant can take it to another Mac. macOS lets only the build
        /// that saved an item read it, and asks the user after an update.
        case login

        static var ofThisBuild: Keychain {
            #if FREE_BUILD
            .login
            #else
            .dataProtection
            #endif
        }
    }

    let service: String
    let keychain: Keychain

    init(service: String, keychain: Keychain = .ofThisBuild) {
        self.service = service
        self.keychain = keychain
    }

    /// Stores `data`. Throws `KeychainError.duplicateItem` if it already exists.
    func save(_ data: Data, account: String) throws(KeychainError) {
        var query = baseQuery(account: account)
        query[kSecValueData as String] = data
        // The login keychain has no such classes.
        if keychain == .dataProtection {
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    /// Returns stored data, or `nil` if no item exists.
    func load(account: String) throws(KeychainError) -> Data? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw .unexpectedData }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    /// Replaces existing data, or adds it if absent.
    func update(_ data: Data, account: String) throws(KeychainError) {
        let attributes = [kSecValueData as String: data] as CFDictionary
        let status = SecItemUpdate(baseQuery(account: account) as CFDictionary, attributes)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            try save(data, account: account)
        default:
            throw KeychainError(status: status)
        }
    }

    /// Deletes the item. Succeeds silently if it does not exist.
    func delete(account: String) throws(KeychainError) {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: keychain == .dataProtection,
        ]
    }
}
