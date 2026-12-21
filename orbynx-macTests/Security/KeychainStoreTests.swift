import Foundation
import Security
import Testing
@testable import orbynx_mac

/// Each test instance uses a unique service so tests never touch real
/// identity items and never collide with each other.
@Suite("KeychainStore", .serialized)
final class KeychainStoreTests {
    let store = KeychainStore(service: "com.orbynx.tests.\(UUID().uuidString)")
    let account = "test-account"

    deinit {
        try? store.delete(account: account)
        try? store.delete(account: "other-account")
    }

    private func text(_ data: Data?) -> String {
        data.map { "\"\(String(decoding: $0, as: UTF8.self))\"" } ?? "nil"
    }

    @Test func loadMissingItemReturnsNil() throws {
        let loaded = try store.load(account: account)
        TestLog.log("service=\(store.service) load → \(text(loaded))")
        #expect(loaded == nil)
    }

    @Test func saveThenLoadRoundTrips() throws {
        let data = Data("secret".utf8)
        try store.save(data, account: account)
        let loaded = try store.load(account: account)
        TestLog.log("saved \(text(data)) → loaded \(text(loaded))")
        #expect(loaded == data)
    }

    @Test func savingDuplicateThrowsDuplicateItem() throws {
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

    @Test func updateOverwritesExistingItem() throws {
        try store.save(Data("old".utf8), account: account)
        try store.update(Data("new".utf8), account: account)
        let loaded = try store.load(account: account)
        TestLog.log("saved \"old\", updated \"new\" → loaded \(text(loaded))")
        #expect(loaded == Data("new".utf8))
    }

    @Test func updateAddsMissingItem() throws {
        try store.update(Data("added".utf8), account: account)
        let loaded = try store.load(account: account)
        TestLog.log("update on empty → loaded \(text(loaded))")
        #expect(loaded == Data("added".utf8))
    }

    @Test func deleteRemovesItem() throws {
        try store.save(Data("x".utf8), account: account)
        try store.delete(account: account)
        let loaded = try store.load(account: account)
        TestLog.log("after delete → loaded \(text(loaded))")
        #expect(loaded == nil)
    }

    @Test func deleteMissingItemSucceeds() throws {
        try store.delete(account: account)
        TestLog.log("delete of missing item succeeded")
    }

    @Test func itemsAreIsolatedByAccount() throws {
        try store.save(Data("a".utf8), account: account)
        try store.save(Data("b".utf8), account: "other-account")
        let a = try store.load(account: account)
        let b = try store.load(account: "other-account")
        TestLog.log("\(account) → \(text(a)), other-account → \(text(b))")
        #expect(a == Data("a".utf8))
        #expect(b == Data("b".utf8))
    }

    @Test func itemsAreIsolatedByService() throws {
        let otherStore = KeychainStore(service: "com.orbynx.tests.\(UUID().uuidString)")
        defer { try? otherStore.delete(account: account) }
        try store.save(Data("mine".utf8), account: account)
        let fromOther = try otherStore.load(account: account)
        TestLog.log("other service load → \(text(fromOther))")
        #expect(fromOther == nil)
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
