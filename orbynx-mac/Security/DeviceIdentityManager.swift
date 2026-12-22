import CryptoKit
import Foundation
import Synchronization

/// Owns this device's long-term identity: loads it from the Keychain, or
/// generates and persists a new one on first use. The private key never
/// leaves the Keychain except in memory.
nonisolated final class DeviceIdentityManager: Sendable {
    static let defaultService = "com.orbynx.identity"
    static let privateKeyAccount = "device-identity.x25519.private"

    private let store: KeychainStore
    private let cached = Mutex<DeviceIdentity?>(nil)

    init(store: KeychainStore = KeychainStore(service: DeviceIdentityManager.defaultService)) {
        self.store = store
    }

    /// Returns the persisted identity, creating and storing one if none exists.
    func loadOrCreateIdentity() throws(DeviceIdentityError) -> DeviceIdentity {
        try cached.withLock { (cache) throws(DeviceIdentityError) -> DeviceIdentity in
            if let identity = cache { return identity }
            let identity = try loadOrCreateFromStore()
            cache = identity
            return identity
        }
    }

    func getPublicKey() throws(DeviceIdentityError) -> Curve25519.KeyAgreement.PublicKey {
        try loadOrCreateIdentity().publicKey
    }

    func getPrivateKey() throws(DeviceIdentityError) -> Curve25519.KeyAgreement.PrivateKey {
        try loadOrCreateIdentity().privateKey
    }

    /// The private key as its 32 raw bytes, for the Noise library only.
    /// Never log, store or send them.
    func getPrivateKeyBytes() throws(DeviceIdentityError) -> Data {
        try loadOrCreateIdentity().privateKey.rawRepresentation
    }

    // MARK: - Private

    private func loadOrCreateFromStore() throws(DeviceIdentityError) -> DeviceIdentity {
        if let identity = try loadFromStore() {
            return identity
        }

        let identity = DeviceIdentity.generate()
        do {
            try store.save(identity.privateKey.rawRepresentation, account: Self.privateKeyAccount)
            return identity
        } catch .duplicateItem {
            // Another process stored an identity first; use that one.
            guard let existing = try loadFromStore() else {
                throw .keychain(.itemNotFound)
            }
            return existing
        } catch {
            throw .keychain(error)
        }
    }

    private func loadFromStore() throws(DeviceIdentityError) -> DeviceIdentity? {
        let data: Data?
        do {
            data = try store.load(account: Self.privateKeyAccount)
        } catch {
            throw .keychain(error)
        }
        guard let data else { return nil }

        // Never silently replace a corrupted identity: surface it explicitly.
        guard let privateKey = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: data) else {
            throw .invalidKeyData
        }
        return DeviceIdentity(privateKey: privateKey)
    }
}
