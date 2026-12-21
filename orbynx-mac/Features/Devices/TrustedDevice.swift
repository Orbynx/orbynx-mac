import Foundation
import SwiftData

/// A device this Mac has paired with and trusts (AGENTS.md §8), persisted
/// with SwiftData.
///
/// Only `TrustedDeviceStore` creates, changes or deletes these. Views get
/// `LinkedDevice` snapshots instead, so UI code cannot change a pinned
/// identity by writing to a model object.
///
/// The connection status is not stored: it describes the live connection,
/// not the device, and is filled in when the store builds a snapshot.
///
/// Uniqueness of `deviceId` and `fingerprint` is enforced by the store, not
/// by `@Attribute(.unique)`: SwiftData resolves a unique conflict by
/// overwriting the existing row, which would silently replace a pinned
/// identity.
@Model
final class TrustedDevice {
    #Index<TrustedDevice>([\.deviceId], [\.fingerprint])

    /// Identifier the remote device chose (`DeviceIdentifier` rules).
    private(set) var deviceId: String
    /// Name the user sees, such as "Pixel 9 Pro".
    var name: String
    /// Hardware model, such as "Google Pixel 9 Pro".
    var model: String
    /// Operating system and version, such as "Android 16".
    var operatingSystem: String
    /// `LinkedDevice.Kind` raw value.
    private(set) var kindRawValue: String
    /// The device's long-term identity: its 32-byte raw X25519 public key.
    /// Pinned at pairing and never changed in place. A device that presents
    /// another key must be paired again.
    private(set) var publicKey: Data
    /// Lowercase hex SHA-256 of `publicKey`.
    private(set) var fingerprint: String
    private(set) var pairedAt: Date
    var lastConnectedAt: Date?

    init(
        deviceId: String,
        name: String,
        model: String,
        operatingSystem: String,
        kind: LinkedDevice.Kind,
        publicKey: Data,
        pairedAt: Date
    ) {
        self.deviceId = deviceId
        self.name = name
        self.model = model
        self.operatingSystem = operatingSystem
        self.kindRawValue = kind.rawValue
        self.publicKey = publicKey
        self.fingerprint = DeviceIdentity.fingerprint(ofPublicKeyData: publicKey)
        self.pairedAt = pairedAt
        self.lastConnectedAt = nil
    }

    var kind: LinkedDevice.Kind {
        LinkedDevice.Kind(rawValue: kindRawValue) ?? .phone
    }
}
