import Foundation

/// Errors raised by `TrustedDeviceStore`.
nonisolated enum TrustedDeviceStoreError: Error, Equatable, Sendable {
    /// The device id breaks the `DeviceIdentifier` rules.
    case invalidDeviceId
    /// The public key is not 32 bytes.
    case invalidPublicKey
    /// A text field is empty, too long or contains control characters.
    case invalidField(String)
    /// This device is already trusted with the same identity.
    case alreadyTrusted(deviceId: String)
    /// This device id is trusted with a different public key. Never accept
    /// this as a normal reconnection: the device must be revoked and paired
    /// again.
    case identityChanged(deviceId: String)
    /// The public key already belongs to another trusted device.
    case identityInUse(byDeviceId: String)
    /// No trusted device has this id.
    case deviceNotFound(deviceId: String)
    /// SwiftData failed to open, read or save the store.
    case persistence(String)
}

extension TrustedDeviceStoreError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .invalidDeviceId:
            "The device identifier is invalid."
        case .invalidPublicKey:
            "The device's public key is invalid."
        case .invalidField(let field):
            "The device's \(field) is invalid."
        case .alreadyTrusted(let deviceId):
            "Device \(deviceId) is already linked."
        case .identityChanged(let deviceId):
            "Device \(deviceId) presented a different identity than the one it was linked with."
        case .identityInUse(let deviceId):
            "This identity already belongs to linked device \(deviceId)."
        case .deviceNotFound(let deviceId):
            "Device \(deviceId) is not linked."
        case .persistence(let message):
            "The device list could not be saved or loaded: \(message)"
        }
    }
}
