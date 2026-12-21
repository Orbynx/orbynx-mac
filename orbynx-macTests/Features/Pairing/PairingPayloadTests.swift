import CryptoKit
import Foundation
import Testing
@testable import orbynx_mac

@Suite("PairingPayload")
struct PairingPayloadTests {
    // Golden vector. Android must produce and accept exactly this string.
    static let goldenSessionId = UUID(uuidString: "6F1E2D3C-4B5A-4978-8A6B-5C4D3E2F1A0B")!
    static let goldenKey = Data(0..<32)
    static let goldenExpiry = Date(timeIntervalSince1970: 1_798_000_000)
    static let golden =
        "orbynx://pair?v=1&sid=6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b&host=192.168.1.10&port=47000"
        + "&pk=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8&exp=1798000000"

    private func goldenPayload(host: String = "192.168.1.10") throws -> PairingPayload {
        try PairingPayload(
            sessionId: Self.goldenSessionId,
            endpoint: PairingEndpoint(host: host, port: 47000),
            publicKey: Self.goldenKey,
            expiresAt: Self.goldenExpiry
        )
    }

    // MARK: - Encoding

    @Test func encodesGoldenVector() throws {
        let encoded = try goldenPayload().encoded()
        TestLog.log("payload = \(encoded)")
        #expect(encoded == Self.golden)
    }

    @Test func decodesGoldenVector() throws {
        #expect(try PairingPayload.decode(Self.golden) == goldenPayload())
    }

    @Test func payloadFromSessionCarriesSessionFields() throws {
        let manager = PairingSessionManager()
        let session = try manager.createSession(endpoint: PairingEndpoint(host: "10.0.0.2", port: 51000))
        let payload = PairingPayload(session: session)

        #expect(payload.version == 1)
        #expect(payload.sessionId == session.sessionId)
        #expect(payload.endpoint == session.endpoint)
        #expect(payload.publicKey == session.localPublicKeyData)
        #expect(payload.expiresAt.timeIntervalSince1970 == session.expiresAt.timeIntervalSince1970.rounded(.down))
        #expect(try PairingPayload.decode(payload.encoded()) == payload)
    }

    @Test func publicKeyRoundTripsForRandomKeys() throws {
        for _ in 0..<64 {
            let key = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
            let payload = try PairingPayload(
                sessionId: UUID(),
                endpoint: PairingEndpoint(host: "192.168.0.5", port: 1),
                publicKey: key,
                expiresAt: Date()
            )
            let encoded = payload.encoded()
            let query = encoded.dropFirst("orbynx://pair?".count)
            #expect(!query.contains("+") && !query.contains("/"))
            #expect(query.split(separator: "&").filter { $0.contains("=") }.count == 6)
            #expect(try PairingPayload.decode(encoded).publicKey == key)
        }
    }

    @Test(arguments: [
        ("fe80::1%en0", "fe80%3A%3A1%25en0"),
        ("my-mac.local", "my-mac.local"),
        ("a b&c=d", "a%20b%26c%3Dd"),
        ("café", "caf%C3%A9"),
    ])
    func percentEncodesHosts(host: String, expected: String) throws {
        let payload = try goldenPayload(host: host)
        #expect(payload.encoded().contains("&host=\(expected)&"))
        #expect(try PairingPayload.decode(payload.encoded()).endpoint.host == host)
    }

    @Test func dropsSubsecondExpiry() throws {
        let payload = try PairingPayload(
            sessionId: Self.goldenSessionId,
            endpoint: PairingEndpoint(host: "h", port: 1),
            publicKey: Self.goldenKey,
            expiresAt: Date(timeIntervalSince1970: 100.9)
        )
        #expect(payload.encoded().hasSuffix("&exp=100"))
    }

    @Test func rejectsWrongKeyLengthOrVersionOnInit() throws {
        let endpoint = try PairingEndpoint(host: "h", port: 1)
        #expect(throws: PairingError.invalidPayload) {
            try PairingPayload(sessionId: UUID(), endpoint: endpoint, publicKey: Data(count: 31), expiresAt: Date())
        }
        #expect(throws: PairingError.invalidPayload) {
            try PairingPayload(version: 2, sessionId: UUID(), endpoint: endpoint, publicKey: Self.goldenKey, expiresAt: Date())
        }
    }

    // MARK: - Decoding

    @Test func acceptsAnyParameterOrderAndIgnoresUnknownParameters() throws {
        let reordered = "orbynx://pair?exp=1798000000&pk=AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
            + "&port=47000&host=192.168.1.10&sid=6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b&v=1&name=future"
        #expect(try PairingPayload.decode(reordered) == goldenPayload())
    }

    static let malformed: [(String, String)] = [
        ("wrong scheme", golden.replacingOccurrences(of: "orbynx://", with: "https://")),
        ("wrong action", golden.replacingOccurrences(of: "//pair?", with: "//join?")),
        ("unsupported version", golden.replacingOccurrences(of: "v=1&", with: "v=2&")),
        ("leading-zero version", golden.replacingOccurrences(of: "v=1&", with: "v=01&")),
        ("missing sid", golden.replacingOccurrences(of: "sid=6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b&", with: "")),
        ("uppercase sid", golden.replacingOccurrences(of: "6f1e2d3c", with: "6F1E2D3C")),
        ("malformed sid", golden.replacingOccurrences(of: "6f1e2d3c-", with: "6f1e2d3c")),
        ("duplicate parameter", golden + "&port=1"),
        ("empty host", golden.replacingOccurrences(of: "host=192.168.1.10", with: "host=")),
        ("unescaped reserved char in host", golden.replacingOccurrences(of: "host=192.168.1.10", with: "host=a:b")),
        ("lowercase escape in host", golden.replacingOccurrences(of: "host=192.168.1.10", with: "host=a%3ab")),
        ("escaped unreserved char in host", golden.replacingOccurrences(of: "host=192.168.1.10", with: "host=%41")),
        ("truncated escape in host", golden.replacingOccurrences(of: "host=192.168.1.10", with: "host=a%3")),
        ("invalid UTF-8 host", golden.replacingOccurrences(of: "host=192.168.1.10", with: "host=%C3")),
        ("whitespace host", golden.replacingOccurrences(of: "host=192.168.1.10", with: "host=%20a")),
        ("port zero", golden.replacingOccurrences(of: "port=47000", with: "port=0")),
        ("port too large", golden.replacingOccurrences(of: "port=47000", with: "port=65536")),
        ("negative port", golden.replacingOccurrences(of: "port=47000", with: "port=-1")),
        ("leading-zero port", golden.replacingOccurrences(of: "port=47000", with: "port=047000")),
        ("short key", golden.replacingOccurrences(of: "Hh8&", with: "&")),
        ("padded key", golden.replacingOccurrences(of: "Hh8&", with: "Hh8=&")),
        ("standard base64 key", golden.replacingOccurrences(of: "AAEC", with: "+AEC")),
        ("non-canonical key bits", golden.replacingOccurrences(of: "Hh8&", with: "Hh9&")),
        ("non-numeric expiry", golden.replacingOccurrences(of: "exp=1798000000", with: "exp=soon")),
        ("parameter without value", golden + "&flag"),
        ("empty parameter", golden + "&"),
    ]

    @Test(arguments: malformed)
    func rejectsMalformedPayload(name: String, text: String) {
        #expect(throws: PairingError.invalidPayload, "\(name)") { try PairingPayload.decode(text) }
    }

    @Test func encodingContainsNoSecrets() throws {
        let manager = PairingSessionManager()
        let session = try manager.createSession(endpoint: PairingEndpoint(host: "10.0.0.2", port: 51000))
        let encoded = PairingPayload(session: session).encoded()
        let privateKey = session.localKeyPair.rawRepresentation
        for representation in [privateKey.base64EncodedString(), TestLog.hex(privateKey)] {
            #expect(!encoded.contains(representation))
        }
    }
}
