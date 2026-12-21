import CryptoKit
import Foundation

/// Local network address the Android app connects to after scanning the QR.
nonisolated struct PairingEndpoint: Equatable, Hashable, Sendable {
    let host: String
    let port: UInt16

    init(host: String, port: UInt16) throws(PairingError) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, port != 0 else { throw .invalidEndpoint }
        self.host = trimmed
        self.port = port
    }
}

/// A temporary, single-use pairing session.
///
/// Created on the Mac with a fresh ephemeral X25519 key pair. The remote
/// fields (`remoteDeviceId`, `remotePublicKey`, `remoteDetails`,
/// `sharedSecret`) are `nil` until the Android device connects and keys are
/// exchanged. They are validated before they are set.
///
/// The ephemeral private key and shared secret live in memory only and are
/// never persisted or transmitted.
nonisolated struct PairingSession: Sendable {
    let sessionId: UUID
    let createdAt: Date
    let expiresAt: Date
    let endpoint: PairingEndpoint

    /// Ephemeral key pair for this session only (not the long-term identity).
    let localKeyPair: Curve25519.KeyAgreement.PrivateKey

    internal(set) var state: PairingState
    internal(set) var sharedSecret: SymmetricKey?
    internal(set) var remoteDeviceId: String?
    /// The remote device's long-term identity key. It is pinned in the
    /// trusted-device store when the user approves.
    internal(set) var remotePublicKey: Curve25519.KeyAgreement.PublicKey?
    /// Name, model, OS and kind the remote device reported.
    internal(set) var remoteDetails: DeviceDetails?
    /// Reason for the `failed` state, if any.
    internal(set) var failure: PairingError?

    init(
        sessionId: UUID = UUID(),
        createdAt: Date,
        expiresAt: Date,
        endpoint: PairingEndpoint,
        localKeyPair: Curve25519.KeyAgreement.PrivateKey,
        state: PairingState = .waitingForDevice,
        sharedSecret: SymmetricKey? = nil,
        remoteDeviceId: String? = nil,
        remotePublicKey: Curve25519.KeyAgreement.PublicKey? = nil
    ) {
        self.sessionId = sessionId
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.endpoint = endpoint
        self.localKeyPair = localKeyPair
        self.state = state
        self.sharedSecret = sharedSecret
        self.remoteDeviceId = remoteDeviceId
        self.remotePublicKey = remotePublicKey
    }

    /// Raw 32-byte ephemeral public key (shareable, goes into the QR payload).
    var localPublicKeyData: Data { localKeyPair.publicKey.rawRepresentation }

    func isExpired(at date: Date) -> Bool { date >= expiresAt }
}
