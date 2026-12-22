import CryptoKit
import Foundation
import Testing
@testable import orbynx_mac

@Suite("DeviceIdentity")
struct DeviceIdentityTests {
    @Test func publicKeyMatchesPrivateKey() {
        let identity = DeviceIdentity.generate()
        TestLog.identity(identity)
        TestLog.log("derived publicKey = \(TestLog.hex(identity.privateKey.publicKey.rawRepresentation))")
        #expect(identity.publicKey.rawRepresentation == identity.privateKey.publicKey.rawRepresentation)
        #expect(identity.publicKeyData.count == 32)
    }

    @Test func fingerprintIsSHA256HexOfRawPublicKey() {
        let identity = DeviceIdentity.generate()
        let expected = SHA256.hash(data: identity.publicKeyData)
            .map { String(format: "%02x", $0) }.joined()
        TestLog.identity(identity)
        TestLog.log("expected SHA-256    = \(expected)")
        #expect(identity.fingerprint == expected)
        #expect(identity.fingerprint.count == 64)
        #expect(identity.fingerprint.allSatisfy { "0123456789abcdef".contains($0) })
    }

    @Test func fingerprintKnownVector() {
        // SHA-256 of 32 zero bytes. Android must produce the same value.
        let fingerprint = DeviceIdentity.fingerprint(ofPublicKeyData: Data(count: 32))
        TestLog.log("fingerprint(32 zero bytes) = \(fingerprint)")
        #expect(fingerprint == "66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925")
    }

    @Test func identityRestoredFromRawKeyIsIdentical() throws {
        let original = DeviceIdentity.generate()
        let restored = DeviceIdentity(
            privateKey: try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: original.privateKey.rawRepresentation)
        )
        TestLog.identity(original, label: "original")
        TestLog.identity(restored, label: "restored")
        #expect(restored.publicKeyData == original.publicKeyData)
        #expect(restored.fingerprint == original.fingerprint)
    }

    @Test func generatedIdentitiesAreUnique() {
        let a = DeviceIdentity.generate()
        let b = DeviceIdentity.generate()
        TestLog.identity(a, label: "a")
        TestLog.identity(b, label: "b")
        #expect(a.publicKeyData != b.publicKeyData)
        #expect(a.fingerprint != b.fingerprint)
    }

    /// The low-order points of Curve25519, as X25519 public keys.
    static let lowOrderKeys: [Data] = [
        "0000000000000000000000000000000000000000000000000000000000000000",
        "0100000000000000000000000000000000000000000000000000000000000000",
        "e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800",
        "5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157",
        "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
        "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f",
    ].map { hex in
        Data(stride(from: 0, to: 64, by: 2).map { UInt8(hex.dropFirst($0).prefix(2), radix: 16)! })
    }

    @Test func publicKeysThatIdentifyNobodyAreInvalid() {
        for key in Self.lowOrderKeys {
            #expect(!DeviceIdentity.isValidPublicKey(key), "\(TestLog.hex(key))")
        }
        for count in [0, 31, 33] { #expect(!DeviceIdentity.isValidPublicKey(Data(repeating: 9, count: count))) }
        for _ in 0..<20 { #expect(DeviceIdentity.isValidPublicKey(DeviceIdentity.generate().publicKeyData)) }
    }
}
