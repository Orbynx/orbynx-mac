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
}
