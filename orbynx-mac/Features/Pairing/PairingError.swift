import Foundation

/// Errors raised during QR-based pairing.
nonisolated enum PairingError: Error, Equatable, Sendable {
    /// No session exists for the given identifier.
    case sessionNotFound(UUID)
    /// The session's lifetime has elapsed.
    case sessionExpired
    /// The requested state change is not allowed (includes reuse of a
    /// finished session).
    case invalidStateTransition(from: PairingState, to: PairingState)
    /// Session lifetime must be positive.
    case invalidTimeToLive
    /// Endpoint host is empty or port is 0.
    case invalidEndpoint
    /// Remote device identifier is empty or malformed.
    case invalidRemoteDeviceId
    /// Remote public key is not a valid 32-byte X25519 key.
    case invalidRemotePublicKey
    /// The remote device's name, model or operating system is malformed.
    case invalidRemoteDeviceDetails
    /// The trusted-device store refused the device or failed: for example
    /// it is already linked, or its id is linked with a different identity.
    case trustedDeviceStore(TrustedDeviceStoreError)
    /// X25519 key agreement or key derivation failed.
    case keyAgreementFailed
    /// The user declined the pairing request.
    case rejectedByUser
    /// The pairing was cancelled on this device (by the user, or because a
    /// new pairing replaced it) before it completed.
    case cancelled
    /// A QR pairing payload is malformed or uses an unsupported version.
    case invalidPayload
}

extension PairingError {
    /// Maps a security-layer key agreement error to its pairing error.
    nonisolated init(_ error: KeyAgreementError) {
        switch error {
        case .invalidPublicKey: self = .invalidRemotePublicKey
        case .agreementFailed: self = .keyAgreementFailed
        }
    }
}

extension PairingError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .sessionNotFound(let id):
            return "Pairing session \(id.uuidString) was not found."
        case .sessionExpired:
            return "The pairing session has expired."
        case .invalidStateTransition(let from, let to):
            return "Pairing cannot move from \(from.rawValue) to \(to.rawValue)."
        case .invalidTimeToLive:
            return "Pairing session lifetime must be greater than zero."
        case .invalidEndpoint:
            return "The pairing endpoint is invalid."
        case .invalidRemoteDeviceId:
            return "The remote device identifier is invalid."
        case .invalidRemotePublicKey:
            return "The remote device public key is invalid."
        case .invalidRemoteDeviceDetails:
            return "The remote device's name, model or operating system is invalid."
        case .trustedDeviceStore(let error):
            return error.localizedDescription
        case .keyAgreementFailed:
            return "Key agreement with the remote device failed."
        case .rejectedByUser:
            return "Pairing was rejected."
        case .cancelled:
            return "Pairing was cancelled."
        case .invalidPayload:
            return "The pairing code is invalid."
        }
    }
}
