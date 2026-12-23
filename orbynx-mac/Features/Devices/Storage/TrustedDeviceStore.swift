import Foundation
import Observation
import SwiftData

/// Stores the devices this Mac trusts. It is the only code that reads or
/// writes `TrustedDevice` records.
///
/// - **Pinned identities.** A device is stored with its long-term public key.
///   A device id that comes back with another key is rejected with
///   `identityChanged`, both when adding it and in `authenticate`; it is never
///   treated as a normal reconnection.
/// - **One identity per device.** A public key already trusted under another
///   device id is rejected.
/// - **Untrusted input.** Ids, keys and `DeviceDetails` are validated before
///   anything is written.
/// - **Local only.** The store never syncs through CloudKit (§7). It holds
///   public keys only. Private keys stay in the Keychain.
///
/// Main-actor isolated (project default) and `@Observable`: `devices` is
/// refreshed after every change, so views redraw on their own.
@Observable
final class TrustedDeviceStore {
    /// Every trusted device, most recently paired first.
    private(set) var devices: [LinkedDevice] = []

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let now: () -> Date

    /// - Parameters:
    ///   - container: from `makeContainer`. Tests pass an in-memory one.
    ///   - now: the clock used for pairing and connection times.
    init(container: ModelContainer, now: @escaping () -> Date = Date.init) throws(TrustedDeviceStoreError) {
        context = ModelContext(container)
        // Nothing is written except through `save()` below, so a failed
        // change can be rolled back as a whole.
        context.autosaveEnabled = false
        self.now = now
        try reload()
    }

    /// Opens the store on disk, in the app's Application Support folder.
    static func openDefault() throws(TrustedDeviceStoreError) -> TrustedDeviceStore {
        try TrustedDeviceStore(container: makeContainer())
    }

    /// - Parameters:
    ///   - url: the store file. `nil` uses the default location.
    ///   - inMemory: keeps everything in memory, for tests and previews.
    static func makeContainer(url: URL? = nil, inMemory: Bool = false) throws(TrustedDeviceStoreError) -> ModelContainer {
        let schema = Schema([TrustedDevice.self])
        let configuration = if inMemory {
            // A unique name keeps each in-memory container separate.
            ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else if let url {
            ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        } else {
            ModelConfiguration("TrustedDevices", schema: schema, cloudKitDatabase: .none)
        }
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            throw .persistence(error.localizedDescription)
        }
    }

    // MARK: - Reading

    /// The trusted device with this id, or `nil`.
    func device(id deviceId: String) throws(TrustedDeviceStoreError) -> LinkedDevice? {
        try record(id: deviceId).map(snapshot)
    }

    /// The key pinned when the device was linked.
    func publicKey(of deviceId: String) throws(TrustedDeviceStoreError) -> Data {
        guard let device = try record(id: deviceId) else { throw .deviceNotFound(deviceId: deviceId) }
        return device.publicKey
    }

    /// Checks a connecting device against the identity it was paired with.
    ///
    /// - Throws: `deviceNotFound` if the device is not trusted, and
    ///   `identityChanged` if `publicKey` is not its pinned key.
    @discardableResult
    func authenticate(deviceId: String, publicKey: Data) throws(TrustedDeviceStoreError) -> LinkedDevice {
        guard let device = try record(id: deviceId) else { throw .deviceNotFound(deviceId: deviceId) }
        guard device.publicKey == publicKey else { throw .identityChanged(deviceId: deviceId) }
        return snapshot(device)
    }

    // MARK: - Writing

    /// Checks, without writing anything, that `addTrustedDevice` would
    /// accept this id and key. Pairing calls it before asking the user to
    /// approve, so a conflict is reported up front.
    ///
    /// - Throws: `invalidDeviceId` or `invalidPublicKey` for bad input;
    ///   `identityChanged` if the device id is stored with another key;
    ///   `identityInUse` if another device has this public key.
    func checkCanTrust(deviceId: String, publicKey: Data) throws(TrustedDeviceStoreError) {
        guard DeviceIdentifier.isValid(deviceId) else { throw .invalidDeviceId }
        guard publicKey.count == 32 else { throw .invalidPublicKey }
        if let existing = try record(id: deviceId) {
            // The same device with the same key may link again: that repairs a
            // pairing that only one side still has.
            guard existing.publicKey == publicKey else { throw .identityChanged(deviceId: deviceId) }
            return
        }
        let fingerprint = DeviceIdentity.fingerprint(ofPublicKeyData: publicKey)
        if let owner = try record(fingerprint: fingerprint) {
            throw .identityInUse(byDeviceId: owner.deviceId)
        }
    }

    /// Trusts a newly paired device. Only `PairingService` calls it, after
    /// both users approved the pairing. If the same device links again with
    /// the same key, only its name, model and OS are updated.
    ///
    /// - Throws: everything `checkCanTrust` throws, and `invalidField` if
    ///   `details` does not validate.
    @discardableResult
    func addTrustedDevice(
        id deviceId: String,
        details: DeviceDetails,
        publicKey: Data
    ) throws(TrustedDeviceStoreError) -> LinkedDevice {
        try checkCanTrust(deviceId: deviceId, publicKey: publicKey)
        let details = try details.validated()

        if let existing = try record(id: deviceId) {
            existing.name = details.name
            existing.model = details.model
            existing.operatingSystem = details.operatingSystem
            try save()
            return snapshot(existing)
        }
        let device = TrustedDevice(
            deviceId: deviceId,
            name: details.name,
            model: details.model,
            operatingSystem: details.operatingSystem,
            kind: details.kind,
            publicKey: publicKey,
            pairedAt: now()
        )
        context.insert(device)
        try save()
        return snapshot(device)
    }

    /// Records that the device was connected just now. It must have proven its
    /// pinned key.
    ///
    /// - Parameter details: what the device says about itself now, if it did.
    func recordConnection(deviceId: String, details: DeviceDetails? = nil) throws(TrustedDeviceStoreError) {
        guard let device = try record(id: deviceId) else { throw .deviceNotFound(deviceId: deviceId) }
        if let details = try details?.validated() {
            device.name = details.name
            device.model = details.model
            device.operatingSystem = details.operatingSystem
        }
        device.lastConnectedAt = now()
        try save()
    }

    /// Revokes a trusted device: its record and pinned identity are deleted,
    /// so it must pair again to reconnect.
    func revoke(deviceId: String) throws(TrustedDeviceStoreError) {
        guard let device = try record(id: deviceId) else { throw .deviceNotFound(deviceId: deviceId) }
        context.delete(device)
        try save()
    }

    // MARK: - Private

    private func record(id deviceId: String) throws(TrustedDeviceStoreError) -> TrustedDevice? {
        try fetch(FetchDescriptor(predicate: #Predicate { $0.deviceId == deviceId })).first
    }

    private func record(fingerprint: String) throws(TrustedDeviceStoreError) -> TrustedDevice? {
        try fetch(FetchDescriptor(predicate: #Predicate { $0.fingerprint == fingerprint })).first
    }

    private func fetch(_ descriptor: FetchDescriptor<TrustedDevice>) throws(TrustedDeviceStoreError) -> [TrustedDevice] {
        do {
            return try context.fetch(descriptor)
        } catch {
            throw .persistence(error.localizedDescription)
        }
    }

    /// Saves pending changes, or discards all of them if the save fails.
    private func save() throws(TrustedDeviceStoreError) {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw .persistence(error.localizedDescription)
        }
        try reload()
    }

    private func reload() throws(TrustedDeviceStoreError) {
        let all = try fetch(FetchDescriptor(sortBy: [SortDescriptor(\.pairedAt, order: .reverse)]))
        devices = all.map(snapshot)
    }

    private func snapshot(_ device: TrustedDevice) -> LinkedDevice {
        LinkedDevice(
            id: device.deviceId,
            name: device.name,
            model: device.model,
            platform: device.operatingSystem,
            kind: device.kind,
            fingerprint: device.fingerprint,
            pairedAt: device.pairedAt,
            lastConnectedAt: device.lastConnectedAt,
            lastSeenAt: device.lastConnectedAt ?? device.pairedAt
        )
    }
}
