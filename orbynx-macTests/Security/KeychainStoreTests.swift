import Foundation
import Security
import Testing
@testable import orbynx_mac

/// Each test instance uses a unique service so tests never touch real
/// identity items and never collide with each other.
@Suite("KeychainStore", .serialized)
final class KeychainStoreTests {
    let service = "com.orbynx.tests.\(UUID().uuidString)"
    let account = "test-account"

    deinit {
        for keychain in KeychainStore.Keychain.allCases {
            try? store(keychain).delete(account: account)
            try? store(keychain).delete(account: "other-account")
        }
    }

    private func store(_ keychain: KeychainStore.Keychain) -> KeychainStore {
        KeychainStore(service: service, keychain: keychain)
    }

    private func text(_ data: Data?) -> String {
        data.map { "\"\(String(decoding: $0, as: UTF8.self))\"" } ?? "nil"
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func loadMissingItemReturnsNil(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        let loaded = try store.load(account: account)
        TestLog.log("service=\(store.service) load → \(text(loaded))")
        #expect(loaded == nil)
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func saveThenLoadRoundTrips(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        let data = Data("secret".utf8)
        try store.save(data, account: account)
        let loaded = try store.load(account: account)
        TestLog.log("saved \(text(data)) → loaded \(text(loaded))")
        #expect(loaded == data)
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func savingDuplicateThrowsDuplicateItem(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        try store.save(Data("one".utf8), account: account)
        do {
            try store.save(Data("two".utf8), account: account)
            Issue.record("Expected duplicateItem")
        } catch {
            TestLog.log("second save threw \(error) — \(error.localizedDescription)")
            #expect(error == .duplicateItem)
        }
        let loaded = try store.load(account: account)
        TestLog.log("value kept → \(text(loaded))")
        #expect(loaded == Data("one".utf8))
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func updateOverwritesExistingItem(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        try store.save(Data("old".utf8), account: account)
        try store.update(Data("new".utf8), account: account)
        let loaded = try store.load(account: account)
        TestLog.log("saved \"old\", updated \"new\" → loaded \(text(loaded))")
        #expect(loaded == Data("new".utf8))
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func updateAddsMissingItem(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        try store.update(Data("added".utf8), account: account)
        let loaded = try store.load(account: account)
        TestLog.log("update on empty → loaded \(text(loaded))")
        #expect(loaded == Data("added".utf8))
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func deleteRemovesItem(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        try store.save(Data("x".utf8), account: account)
        try store.delete(account: account)
        let loaded = try store.load(account: account)
        TestLog.log("after delete → loaded \(text(loaded))")
        #expect(loaded == nil)
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func deleteMissingItemSucceeds(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        try store.delete(account: account)
        TestLog.log("delete of missing item succeeded")
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func itemsAreIsolatedByAccount(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        try store.save(Data("a".utf8), account: account)
        try store.save(Data("b".utf8), account: "other-account")
        let a = try store.load(account: account)
        let b = try store.load(account: "other-account")
        TestLog.log("\(account) → \(text(a)), other-account → \(text(b))")
        #expect(a == Data("a".utf8))
        #expect(b == Data("b".utf8))
    }

    @Test(arguments: KeychainStore.Keychain.allCases)
    func itemsAreIsolatedByService(in keychain: KeychainStore.Keychain) throws {
        let store = store(keychain)
        let otherStore = KeychainStore(service: "com.orbynx.tests.\(UUID().uuidString)", keychain: keychain)
        defer { try? otherStore.delete(account: account) }
        try store.save(Data("mine".utf8), account: account)
        let fromOther = try otherStore.load(account: account)
        TestLog.log("other service load → \(text(fromOther))")
        #expect(fromOther == nil)
    }

    /// Only the free build may use the login keychain, and it says so when it is built.
    @Test func thisBuildUsesTheDataProtectionKeychain() {
        #expect(KeychainStore(service: service).keychain == .dataProtection)
    }

    @Test func theKeychainsAreSeparate() throws {
        try store(.login).save(Data("login".utf8), account: account)
        #expect(try store(.dataProtection).load(account: account) == nil)
    }
}

@Suite("KeychainError")
struct KeychainErrorTests {
    @Test func mapsKnownStatusCodes() {
        let mappings: [(OSStatus, KeychainError)] = [
            (errSecItemNotFound, .itemNotFound),
            (errSecDuplicateItem, .duplicateItem),
            (errSecAuthFailed, .unhandled(status: errSecAuthFailed)),
        ]
        for (status, expected) in mappings {
            let error = KeychainError(status: status)
            TestLog.log("OSStatus \(status) → \(error)")
            #expect(error == expected)
        }
    }

    @Test func providesDescriptions() {
        let errors: [KeychainError] = [.itemNotFound, .duplicateItem, .unexpectedData, .unhandled(status: errSecAuthFailed)]
        for error in errors {
            TestLog.log("\(error) → \"\(error.errorDescription ?? "")\"")
            #expect(!(error.errorDescription ?? "").isEmpty)
        }
    }
}
