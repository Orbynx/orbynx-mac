import Foundation
import Security

/// Errors raised by `KeychainStore`. Shared so other modules can catch/handle them.
nonisolated enum KeychainError: Error, Equatable, Sendable {
    /// No item exists for the requested service/account.
    case itemNotFound
    /// An item already exists for the requested service/account.
    case duplicateItem
    /// The item exists but its contents were not the expected type.
    case unexpectedData
    /// Any other Security framework failure.
    case unhandled(status: OSStatus)

    init(status: OSStatus) {
        switch status {
        case errSecItemNotFound: self = .itemNotFound
        case errSecDuplicateItem: self = .duplicateItem
        default: self = .unhandled(status: status)
        }
    }
}

extension KeychainError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .itemNotFound:
            return "Keychain item not found."
        case .duplicateItem:
            return "Keychain item already exists."
        case .unexpectedData:
            return "Keychain item contained unexpected data."
        case .unhandled(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
            return "Keychain error \(status): \(message)"
        }
    }
}

/// Errors raised by `KeyAgreement`.
nonisolated enum KeyAgreementError: Error, Equatable, Sendable {
    /// Public key is not a valid 32-byte X25519 key, or reflects our own key.
    case invalidPublicKey
    /// X25519 failed or produced an all-zero (low-order) result.
    case agreementFailed
}

extension KeyAgreementError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .invalidPublicKey:
            return "The public key is invalid."
        case .agreementFailed:
            return "Key agreement failed."
        }
    }
}

/// Errors raised while loading or creating the device identity.
nonisolated enum DeviceIdentityError: Error, Equatable, Sendable {
    /// Stored private key bytes could not be decoded into a valid key.
    case invalidKeyData
    /// Underlying Keychain failure.
    case keychain(KeychainError)
}

extension DeviceIdentityError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .invalidKeyData:
            return "Stored device identity key is invalid or corrupted."
        case .keychain(let error):
            return "Device identity storage failed: \(error.localizedDescription)"
        }
    }
}
