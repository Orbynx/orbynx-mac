import CryptoKit
import Foundation

/// Long-term cryptographic identity of this device installation.
///
/// Uses an X25519 (Curve25519) key pair, the static key type used by the
/// Noise Protocol Framework (`Noise_*_25519_*`). X25519 is standardised
/// (RFC 7748) and available on Android, so the identity is interoperable.
///
/// The fingerprint is the lowercase hex SHA-256 of the 32-byte raw public key.
nonisolated struct DeviceIdentity: Sendable {
    let privateKey: Curve25519.KeyAgreement.PrivateKey
    let publicKey: Curve25519.KeyAgreement.PublicKey
    let fingerprint: String

    init(privateKey: Curve25519.KeyAgreement.PrivateKey) {
        self.privateKey = privateKey
        self.publicKey = privateKey.publicKey
        self.fingerprint = DeviceIdentity.fingerprint(of: privateKey.publicKey)
    }

    /// Generates a brand-new random identity.
    static func generate() -> DeviceIdentity {
        DeviceIdentity(privateKey: Curve25519.KeyAgreement.PrivateKey())
    }

    /// Raw 32-byte public key (the shareable cross-platform representation).
    var publicKeyData: Data { publicKey.rawRepresentation }

    /// Whether `data` is a raw public key that can identify a device: 32 bytes,
    /// and not a low-order point.
    ///
    /// X25519 with a low-order point gives zero for every private key, so
    /// anyone could pass a handshake with it (RFC 7748 §6.1). The Noise
    /// library does not refuse these keys.
    static func isValidPublicKey(_ data: Data) -> Bool {
        guard data.count == 32,
              let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: data),
              let secret = try? Curve25519.KeyAgreement.PrivateKey().sharedSecretFromKeyAgreement(with: key)
        else { return false }
        return secret.withUnsafeBytes { bytes in bytes.contains { $0 != 0 } }
    }

    /// SHA-256 fingerprint (lowercase hex) of a raw X25519 public key.
    static func fingerprint(of publicKey: Curve25519.KeyAgreement.PublicKey) -> String {
        fingerprint(ofPublicKeyData: publicKey.rawRepresentation)
    }

    static func fingerprint(ofPublicKeyData data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
