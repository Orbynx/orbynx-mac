import CryptoKit
import Foundation
import Testing
@testable import orbynx_mac

@Suite("KeyAgreement")
struct KeyAgreementTests {
    private let salt = Data("salt".utf8)
    private let info = Data("orbynx/test".utf8)

    private func bytes(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }

    // MARK: - Key pairs

    @Test func generatesDistinctKeyPairs() {
        let a = KeyAgreement.generateKeyPair()
        let b = KeyAgreement.generateKeyPair()
        TestLog.log("a.publicKey = \(TestLog.hex(a.publicKey.rawRepresentation))")
        TestLog.log("b.publicKey = \(TestLog.hex(b.publicKey.rawRepresentation))")
        #expect(a.publicKey.rawRepresentation.count == KeyAgreement.keyByteCount)
        #expect(a.rawRepresentation != b.rawRepresentation)
    }

    // MARK: - Public key parsing

    @Test func parsesValidPublicKey() throws {
        let raw = KeyAgreement.generateKeyPair().publicKey.rawRepresentation
        let key = try KeyAgreement.parsePublicKey(raw)
        #expect(key.rawRepresentation == raw)
    }

    @Test(arguments: [0, 1, 31, 33, 64])
    func rejectsWrongLengthPublicKey(length: Int) {
        #expect(throws: KeyAgreementError.invalidPublicKey) {
            try KeyAgreement.parsePublicKey(Data(repeating: 0x01, count: length))
        }
    }

    @Test func rejectsReflectedPublicKey() {
        let local = KeyAgreement.generateKeyPair()
        #expect(throws: KeyAgreementError.invalidPublicKey) {
            try KeyAgreement.parsePublicKey(local.publicKey.rawRepresentation, rejecting: local.publicKey)
        }
    }

    // MARK: - Derivation

    @Test func bothSidesDeriveSameKey() throws {
        let alice = KeyAgreement.generateKeyPair()
        let bob = KeyAgreement.generateKeyPair()
        let a = try KeyAgreement.deriveSymmetricKey(privateKey: alice, publicKey: bob.publicKey, salt: salt, info: info)
        let b = try KeyAgreement.deriveSymmetricKey(privateKey: bob, publicKey: alice.publicKey, salt: salt, info: info)
        TestLog.log("alice key = \(TestLog.redacted(bytes(a)))")
        TestLog.log("bob key   = \(TestLog.redacted(bytes(b)))")
        #expect(a == b)
        #expect(bytes(a).count == KeyAgreement.keyByteCount)
    }

    @Test func saltAndInfoChangeTheKey() throws {
        let alice = KeyAgreement.generateKeyPair()
        let bob = KeyAgreement.generateKeyPair()
        let base = try KeyAgreement.deriveSymmetricKey(privateKey: alice, publicKey: bob.publicKey, salt: salt, info: info)
        let otherSalt = try KeyAgreement.deriveSymmetricKey(privateKey: alice, publicKey: bob.publicKey, salt: Data("x".utf8), info: info)
        let otherInfo = try KeyAgreement.deriveSymmetricKey(privateKey: alice, publicKey: bob.publicKey, salt: salt, info: Data("x".utf8))
        #expect(base != otherSalt)
        #expect(base != otherInfo)
    }

    @Test func outputByteCountIsRespected() throws {
        let alice = KeyAgreement.generateKeyPair()
        let bob = KeyAgreement.generateKeyPair()
        let key = try KeyAgreement.deriveSymmetricKey(
            privateKey: alice, publicKey: bob.publicKey, salt: salt, info: info, outputByteCount: 16
        )
        #expect(bytes(key).count == 16)
    }

    @Test func rejectsLowOrderPublicKey() throws {
        // All-zero point gives an all-zero X25519 result (RFC 7748 §6.1).
        let lowOrder = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: Data(count: 32))
        #expect(throws: KeyAgreementError.agreementFailed) {
            try KeyAgreement.deriveSymmetricKey(
                privateKey: KeyAgreement.generateKeyPair(), publicKey: lowOrder, salt: salt, info: info
            )
        }
    }

    @Test func knownVector() throws {
        // Fixed inputs so Android can verify an identical X25519 + HKDF-SHA256 result.
        let alice = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x11, count: 32))
        let bob = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x22, count: 32))
        let key = try KeyAgreement.deriveSymmetricKey(
            privateKey: alice,
            publicKey: bob.publicKey,
            salt: Data([0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]),
            info: Data("orbynx/pairing/v1".utf8)
        )
        let hex = TestLog.hex(bytes(key))
        TestLog.log("known vector = \(hex)")
        // Same parameters as pairing (salt = sessionId 00112233-4455-6677-8899-AABBCCDDEEFF).
        #expect(hex == "861c2487289cd5ee6c34325b85e4e47f802bdbaa832f06e59de95db2d274042e")
    }
}
