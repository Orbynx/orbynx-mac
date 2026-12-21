import CryptoKit
import Foundation
@testable import orbynx_mac

/// Prints readable test output. Lines are prefixed with `[orbynx-test]` so
/// `scripts/test.sh` can show them alongside the test results.
///
/// Private keys are never printed in full, even in tests: only a short
/// redacted prefix is shown so you can tell keys apart.
nonisolated enum TestLog {
    static func log(_ message: String, test: String = #function) {
        print("[orbynx-test] \(test) — \(message)")
        fflush(stdout)
    }

    static func identity(_ identity: DeviceIdentity, label: String = "identity", test: String = #function) {
        log("\(label).publicKey   = \(hex(identity.publicKeyData))", test: test)
        log("\(label).privateKey  = \(redacted(identity.privateKey.rawRepresentation))", test: test)
        log("\(label).fingerprint = \(identity.fingerprint)", test: test)
    }

    static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// First 4 bytes in hex, rest hidden.
    static func redacted(_ data: Data) -> String {
        "\(hex(data.prefix(4)))…(\(data.count) bytes, redacted)"
    }
}
