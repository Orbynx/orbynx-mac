import CryptoKit
import Foundation
import Testing
@testable import orbynx_mac

@Suite("DeviceIdentityManager", .serialized)
final class DeviceIdentityManagerTests {
    let store = KeychainStore(service: "com.orbynx.tests.\(UUID().uuidString)")
    let account = DeviceIdentityManager.privateKeyAccount

    deinit {
        try? store.delete(account: account)
    }

    @Test func createsAndPersistsIdentityWhenNoneExists() throws {
        #expect(try store.load(account: account) == nil)

        let identity = try DeviceIdentityManager(store: store).loadOrCreateIdentity()
        TestLog.identity(identity, label: "created")

        let stored = try #require(try store.load(account: account))
        TestLog.log("keychain item = \(TestLog.redacted(stored))")
        #expect(stored == identity.privateKey.rawRepresentation)
    }

    @Test func returnsSameIdentityOnRepeatedCalls() throws {
        let manager = DeviceIdentityManager(store: store)
        let first = try manager.loadOrCreateIdentity()
        let second = try manager.loadOrCreateIdentity()
        TestLog.log("first.fingerprint  = \(first.fingerprint)")
        TestLog.log("second.fingerprint = \(second.fingerprint)")
        #expect(first.fingerprint == second.fingerprint)
    }

    @Test func newManagerLoadsPersistedIdentity() throws {
        // Simulates an app restart: a fresh manager must reload, not regenerate.
        let original = try DeviceIdentityManager(store: store).loadOrCreateIdentity()
        let reloaded = try DeviceIdentityManager(store: store).loadOrCreateIdentity()
        TestLog.identity(original, label: "beforeRestart")
        TestLog.identity(reloaded, label: "afterRestart")
        #expect(reloaded.publicKeyData == original.publicKeyData)
        #expect(reloaded.fingerprint == original.fingerprint)
    }

    @Test func loadsIdentityStoredByAnotherInstance() throws {
        let existing = DeviceIdentity.generate()
        try store.save(existing.privateKey.rawRepresentation, account: account)

        let loaded = try DeviceIdentityManager(store: store).loadOrCreateIdentity()
        TestLog.log("pre-stored.fingerprint = \(existing.fingerprint)")
        TestLog.log("loaded.fingerprint     = \(loaded.fingerprint)")
        #expect(loaded.fingerprint == existing.fingerprint)
    }

    @Test func getPublicAndPrivateKeyMatchIdentity() throws {
        let manager = DeviceIdentityManager(store: store)
        let identity = try manager.loadOrCreateIdentity()
        let publicKey = try manager.getPublicKey()
        let privateKey = try manager.getPrivateKey()
        TestLog.identity(identity)
        TestLog.log("getPublicKey()  = \(TestLog.hex(publicKey.rawRepresentation))")
        TestLog.log("getPrivateKey() = \(TestLog.redacted(privateKey.rawRepresentation))")
        #expect(publicKey.rawRepresentation == identity.publicKeyData)
        #expect(privateKey.rawRepresentation == identity.privateKey.rawRepresentation)
        #expect(privateKey.publicKey.rawRepresentation == publicKey.rawRepresentation)
    }

    @Test func getPublicKeyCreatesIdentityIfMissing() throws {
        let publicKey = try DeviceIdentityManager(store: store).getPublicKey()
        let reloaded = try DeviceIdentityManager(store: store).loadOrCreateIdentity()
        TestLog.log("getPublicKey() = \(TestLog.hex(publicKey.rawRepresentation))")
        TestLog.log("reloaded       = \(TestLog.hex(reloaded.publicKeyData))")
        #expect(publicKey.rawRepresentation == reloaded.publicKeyData)
    }

    @Test func corruptedKeyThrowsAndIsNotOverwritten() throws {
        let corrupted = Data([0x01, 0x02, 0x03])
        try store.save(corrupted, account: account)

        do {
            _ = try DeviceIdentityManager(store: store).loadOrCreateIdentity()
            Issue.record("Expected invalidKeyData")
        } catch {
            TestLog.log("loading corrupted key threw \(error) — \(error.localizedDescription)")
            #expect(error == .invalidKeyData)
        }
        // The identity must not be silently replaced.
        let stored = try store.load(account: account)
        TestLog.log("keychain item still = \(stored.map(TestLog.hex) ?? "nil")")
        #expect(stored == corrupted)
    }

    @Test func concurrentCallsProduceSingleIdentity() async throws {
        let manager = DeviceIdentityManager(store: store)
        let fingerprints = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<20 {
                group.addTask { try manager.loadOrCreateIdentity().fingerprint }
            }
            return try await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        TestLog.log("20 concurrent calls → \(fingerprints.count) unique fingerprint(s): \(fingerprints.sorted())")
        #expect(fingerprints.count == 1)
        let persisted = try DeviceIdentityManager(store: store).loadOrCreateIdentity()
        #expect(fingerprints.first == persisted.fingerprint)
    }
}
