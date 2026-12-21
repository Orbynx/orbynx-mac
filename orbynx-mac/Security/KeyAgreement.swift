import CryptoKit
import Foundation

/// X25519 key agreement + HKDF-SHA256 key derivation.
///
/// Only uses standard primitives (RFC 7748 X25519, RFC 5869 HKDF) so the
/// same derivation can be reproduced on Android. Feature code (e.g.
/// pairing) chooses the `salt` and `info` that bind a key to its context.
nonisolated enum KeyAgreement {
    /// Size in bytes of a raw X25519 public key and of derived keys.
    static let keyByteCount = 32

    /// Generates a fresh random X25519 key pair.
    static func generateKeyPair() -> Curve25519.KeyAgreement.PrivateKey {
        Curve25519.KeyAgreement.PrivateKey()
    }

    /// Parses a raw 32-byte X25519 public key received from another device.
    ///
    /// - Parameter localPublicKey: our own public key; a remote key equal to
    ///   it (a reflected key) is rejected.
    static func parsePublicKey(
        _ data: Data,
        rejecting localPublicKey: Curve25519.KeyAgreement.PublicKey? = nil
    ) throws(KeyAgreementError) -> Curve25519.KeyAgreement.PublicKey {
        guard data.count == keyByteCount else { throw .invalidPublicKey }
        if let localPublicKey, data == localPublicKey.rawRepresentation {
            throw .invalidPublicKey
        }
        guard let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: data) else {
            throw .invalidPublicKey
        }
        return key
    }

    /// Performs X25519 with `publicKey` and derives a symmetric key:
    ///
    ///     ikm = X25519(privateKey, publicKey)
    ///     key = HKDF-SHA256(ikm, salt, info, outputByteCount)
    ///
    /// An all-zero X25519 result (low-order public key) is rejected, per
    /// RFC 7748 §6.1.
    static func deriveSymmetricKey(
        privateKey: Curve25519.KeyAgreement.PrivateKey,
        publicKey: Curve25519.KeyAgreement.PublicKey,
        salt: Data,
        info: Data,
        outputByteCount: Int = keyByteCount
    ) throws(KeyAgreementError) -> SymmetricKey {
        let agreed: SharedSecret
        do {
            agreed = try privateKey.sharedSecretFromKeyAgreement(with: publicKey)
        } catch {
            throw .agreementFailed
        }
        let isAllZero = agreed.withUnsafeBytes { $0.allSatisfy { $0 == 0 } }
        guard !isAllZero else { throw .agreementFailed }

        return agreed.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: info,
            outputByteCount: outputByteCount
        )
    }
}
