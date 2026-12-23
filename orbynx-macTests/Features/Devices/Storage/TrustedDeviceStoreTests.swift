import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import orbynx_mac

@Suite("TrustedDeviceStore")
struct TrustedDeviceStoreTests {
    /// A fixed clock that tests can move forward.
    final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    let clock = Clock()

    private func makeStore(container: ModelContainer? = nil) throws -> TrustedDeviceStore {
        let clock = clock
        return try TrustedDeviceStore(
            container: container ?? TrustedDeviceStore.makeContainer(inMemory: true),
            now: { clock.now }
        )
    }

    private static func newKey() -> Data {
        Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
    }

    @discardableResult
    private func add(
        _ store: TrustedDeviceStore,
        id: String = "android-\(UUID().uuidString)",
        name: String = "Pixel 9 Pro",
        model: String = "Google Pixel 9 Pro",
        operatingSystem: String = "Android 16",
        kind: LinkedDevice.Kind = .phone,
        key: Data = newKey()
    ) throws(TrustedDeviceStoreError) -> LinkedDevice {
        try store.addTrustedDevice(
            id: id,
            details: DeviceDetails(name: name, model: model, operatingSystem: operatingSystem, kind: kind),
            publicKey: key
        )
    }

    // MARK: - Adding and reading

    @Test func startsEmpty() throws {
        #expect(try makeStore().devices.isEmpty)
    }

    @Test func addsDeviceWithAllFields() throws {
        let store = try makeStore()
        let key = Self.newKey()
        let added = try add(store, id: "android-1", kind: .tablet, key: key)
        TestLog.log("added = \(added)")

        #expect(added.id == "android-1")
        #expect(added.name == "Pixel 9 Pro")
        #expect(added.model == "Google Pixel 9 Pro")
        #expect(added.platform == "Android 16")
        #expect(added.kind == .tablet)
        #expect(added.fingerprint == DeviceIdentity.fingerprint(ofPublicKeyData: key))
        #expect(added.pairedAt == clock.now)
        #expect(added.lastConnectedAt == nil)
        #expect(added.status == .offline)
        #expect(store.devices == [added])
        #expect(try store.device(id: "android-1") == added)
        #expect(try store.device(id: "android-unknown") == nil)
    }

    @Test func listsMostRecentlyPairedFirst() throws {
        let store = try makeStore()
        try add(store, id: "first")
        clock.now += 60
        try add(store, id: "second")
        #expect(store.devices.map(\.id) == ["second", "first"])
    }

    @Test func trimsTextFields() throws {
        let added = try add(try makeStore(), name: "  Pixel  \n", model: " Pixel 9 ", operatingSystem: "\tAndroid 16 ")
        #expect(added.name == "Pixel")
        #expect(added.model == "Pixel 9")
        #expect(added.platform == "Android 16")
    }

    @Test func persistsAcrossRestart() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "orbynx-tests-\(UUID().uuidString)")
            .appending(path: "TrustedDevices.store")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let key = Self.newKey()
        let added = try add(try makeStore(container: TrustedDeviceStore.makeContainer(url: url)), id: "android-1", key: key)

        // A new container on the same file simulates an app restart.
        let reopened = try makeStore(container: TrustedDeviceStore.makeContainer(url: url))
        TestLog.log("reopened.devices = \(reopened.devices.map(\.id))")
        #expect(reopened.devices == [added])
        #expect(try reopened.authenticate(deviceId: "android-1", publicKey: key) == added)
    }

    // MARK: - Pinned identity

    @Test func linkingTheSameDeviceAgainUpdatesItsDetails() throws {
        let store = try makeStore()
        let key = Self.newKey()
        let first = try add(store, id: "android-1", key: key)
        let again = try add(store, id: "android-1", name: "Renamed", key: key)
        #expect(again.name == "Renamed")
        #expect(again.fingerprint == first.fingerprint)
        #expect(store.devices == [again])
    }

    @Test func rejectsKnownDeviceWithChangedIdentity() throws {
        let store = try makeStore()
        let original = Self.newKey()
        try add(store, id: "android-1", key: original)
        #expect(throws: TrustedDeviceStoreError.identityChanged(deviceId: "android-1")) {
            try add(store, id: "android-1", name: "Imposter", key: Self.newKey())
        }
        // The pinned identity and record are untouched.
        let stored = try #require(try store.device(id: "android-1"))
        #expect(stored.name == "Pixel 9 Pro")
        #expect(stored.fingerprint == DeviceIdentity.fingerprint(ofPublicKeyData: original))
    }

    @Test func rejectsIdentityAlreadyUsedByAnotherDevice() throws {
        let store = try makeStore()
        let key = Self.newKey()
        try add(store, id: "android-1", key: key)
        #expect(throws: TrustedDeviceStoreError.identityInUse(byDeviceId: "android-1")) {
            try add(store, id: "android-2", key: key)
        }
        #expect(store.devices.map(\.id) == ["android-1"])
    }

    @Test func authenticatesOnlyThePinnedKey() throws {
        let store = try makeStore()
        let key = Self.newKey()
        let added = try add(store, id: "android-1", key: key)

        #expect(try store.authenticate(deviceId: "android-1", publicKey: key) == added)
        #expect(throws: TrustedDeviceStoreError.identityChanged(deviceId: "android-1")) {
            try store.authenticate(deviceId: "android-1", publicKey: Self.newKey())
        }
        #expect(throws: TrustedDeviceStoreError.deviceNotFound(deviceId: "android-2")) {
            try store.authenticate(deviceId: "android-2", publicKey: key)
        }
    }

    @Test func checkCanTrustReportsConflictsWithoutWriting() throws {
        let store = try makeStore()
        let key = Self.newKey()
        try store.checkCanTrust(deviceId: "android-1", publicKey: key)
        #expect(store.devices.isEmpty)

        try add(store, id: "android-1", key: key)
        try store.checkCanTrust(deviceId: "android-1", publicKey: key)
        #expect(throws: TrustedDeviceStoreError.identityChanged(deviceId: "android-1")) {
            try store.checkCanTrust(deviceId: "android-1", publicKey: Self.newKey())
        }
        #expect(throws: TrustedDeviceStoreError.identityInUse(byDeviceId: "android-1")) {
            try store.checkCanTrust(deviceId: "android-2", publicKey: key)
        }
        #expect(throws: TrustedDeviceStoreError.invalidDeviceId) {
            try store.checkCanTrust(deviceId: "bad id", publicKey: Self.newKey())
        }
        #expect(throws: TrustedDeviceStoreError.invalidPublicKey) {
            try store.checkCanTrust(deviceId: "android-2", publicKey: Data(count: 31))
        }
        #expect(store.devices.count == 1)
    }

    // MARK: - Untrusted input

    @Test(arguments: ["", "has space", "slash/id", "ünïcode", "new\nline", String(repeating: "a", count: 129)])
    func rejectsInvalidDeviceId(_ id: String) throws {
        let store = try makeStore()
        #expect(throws: TrustedDeviceStoreError.invalidDeviceId) { try add(store, id: id) }
        #expect(store.devices.isEmpty)
    }

    @Test func acceptsLongestDeviceId() throws {
        let id = String(repeating: "a", count: DeviceIdentifier.maxLength)
        #expect(try add(try makeStore(), id: id).id == id)
    }

    @Test(arguments: [0, 31, 33, 64])
    func rejectsPublicKeyOfWrongLength(_ count: Int) throws {
        let store = try makeStore()
        #expect(throws: TrustedDeviceStoreError.invalidPublicKey) {
            try add(store, key: Data(repeating: 7, count: count))
        }
    }

    @Test(arguments: ["", "   ", "line\nbreak", "tab\there", String(repeating: "x", count: DeviceDetails.maxTextLength + 1)])
    func rejectsInvalidText(_ text: String) throws {
        let store = try makeStore()
        #expect(throws: TrustedDeviceStoreError.invalidField("name")) { try add(store, name: text) }
        #expect(throws: TrustedDeviceStoreError.invalidField("model")) { try add(store, model: text) }
        #expect(throws: TrustedDeviceStoreError.invalidField("operating system")) {
            try add(store, operatingSystem: text)
        }
        #expect(store.devices.isEmpty)
    }

    // MARK: - Connections and revocation

    @Test func recordsLastConnection() throws {
        let store = try makeStore()
        try add(store, id: "android-1")
        clock.now += 3_600
        try store.recordConnection(deviceId: "android-1")
        #expect(try store.device(id: "android-1")?.lastConnectedAt == clock.now)
        #expect(store.devices.first?.lastConnectedAt == clock.now)
        #expect(throws: TrustedDeviceStoreError.deviceNotFound(deviceId: "android-2")) {
            try store.recordConnection(deviceId: "android-2")
        }
    }

    @Test func aConnectionUpdatesOnlyWhatTheDeviceSaysAboutItself() throws {
        let store = try makeStore()
        let key = Self.newKey()
        let before = try add(store, id: "android-1", key: key)
        clock.now += 60
        try store.recordConnection(deviceId: "android-1", details: .init(name: " New ", model: "M2", operatingSystem: "Android 18", kind: .tablet))
        let after = try #require(try store.device(id: "android-1"))
        #expect([after.name, after.model, after.platform] == ["New", "M2", "Android 18"])
        #expect(after.kind == before.kind && after.pairedAt == before.pairedAt && after.fingerprint == before.fingerprint)
        #expect(try store.publicKey(of: "android-1") == key)

        #expect(throws: TrustedDeviceStoreError.invalidField("name")) {
            try store.recordConnection(deviceId: "android-1", details: .init(name: "", model: "M", operatingSystem: "A", kind: .phone))
        }
        #expect(try store.device(id: "android-1")?.name == "New")
        #expect(throws: TrustedDeviceStoreError.deviceNotFound(deviceId: "android-2")) { try store.publicKey(of: "android-2") }
    }

    @Test func revokedDeviceIsGoneAndMustPairAgain() throws {
        let store = try makeStore()
        let key = Self.newKey()
        try add(store, id: "android-1", key: key)
        try add(store, id: "android-2")

        try store.revoke(deviceId: "android-1")
        #expect(store.devices.map(\.id) == ["android-2"])
        #expect(try store.device(id: "android-1") == nil)
        #expect(throws: TrustedDeviceStoreError.deviceNotFound(deviceId: "android-1")) {
            try store.authenticate(deviceId: "android-1", publicKey: key)
        }
        #expect(throws: TrustedDeviceStoreError.deviceNotFound(deviceId: "android-1")) {
            try store.revoke(deviceId: "android-1")
        }

        // Pairing again, even with a new identity, is accepted after revocation.
        let readded = try add(store, id: "android-1", key: Self.newKey())
        #expect(readded.fingerprint != DeviceIdentity.fingerprint(ofPublicKeyData: key))
    }
}
