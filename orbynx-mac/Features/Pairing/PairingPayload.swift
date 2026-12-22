import Foundation

/// What the Mac puts in the pairing QR code, and the text encoding of it.
///
/// The Android app scans the code, connects to `endpoint`, and runs the Noise
/// handshake with the Mac that holds `publicKey`: this Mac's **long-term**
/// identity key. Nothing in the payload is secret.
///
/// Wire format, version 2 (must match Android exactly):
///
///     orbynx://pair?v=2&sid=<uuid>&host=<host>&port=<port>&pk=<key>&exp=<unix>
///
/// - `v`: payload version, decimal. Only `2` is accepted. In version 1, `pk` was
///   a temporary key.
/// - `sid`: the session id, lowercase canonical UUID (36 chars).
/// - `host`: the listener host. Every byte of its UTF-8 form outside
///   `[A-Za-z0-9-._~]` is percent-encoded as `%XX` (uppercase hex), so an
///   IPv6 `::1` becomes `%3A%3A1`.
/// - `port`: the listener port, decimal, 1–65535, no leading zeros.
/// - `pk`: the 32-byte raw X25519 public key, base64url without padding
///   (RFC 4648 §5, 43 chars).
/// - `exp`: expiry as whole Unix seconds (UTC), rounded down.
///
/// Parameters are always written in that order. A decoder must not depend on
/// the order, must reject a missing or repeated parameter, and must ignore
/// parameters it does not know. Any change to the meaning of a field needs a
/// new `v`.
nonisolated struct PairingPayload: Equatable, Sendable {
    static let currentVersion = 2
    static let scheme = "orbynx"
    static let action = "pair"
    static let publicKeyLength = 32

    let version: Int
    let sessionId: UUID
    let endpoint: PairingEndpoint
    /// This Mac's raw 32-byte X25519 identity key.
    let publicKey: Data
    /// Whole seconds; sub-second precision is dropped by the encoding.
    let expiresAt: Date

    init(
        version: Int = PairingPayload.currentVersion,
        sessionId: UUID,
        endpoint: PairingEndpoint,
        publicKey: Data,
        expiresAt: Date
    ) throws(PairingError) {
        guard version == Self.currentVersion,
              publicKey.count == Self.publicKeyLength
        else { throw .invalidPayload }
        self.version = version
        self.sessionId = sessionId
        self.endpoint = endpoint
        self.publicKey = publicKey
        self.expiresAt = Date(timeIntervalSince1970: expiresAt.timeIntervalSince1970.rounded(.down))
    }

    /// The payload for a session's QR code.
    init(session: PairingSession) {
        // A session's key is always 32 bytes and the version is ours, so
        // the throwing init cannot fail here.
        self.version = Self.currentVersion
        self.sessionId = session.sessionId
        self.endpoint = session.endpoint
        self.publicKey = session.localPublicKey
        self.expiresAt = Date(timeIntervalSince1970: session.expiresAt.timeIntervalSince1970.rounded(.down))
    }

    // MARK: - Encoding

    /// The string to put in the QR code.
    func encoded() -> String {
        let fields = [
            ("v", String(version)),
            ("sid", sessionId.uuidString.lowercased()),
            ("host", Self.percentEncode(endpoint.host)),
            ("port", String(endpoint.port)),
            ("pk", Self.base64URLEncode(publicKey)),
            ("exp", String(Int64(expiresAt.timeIntervalSince1970))),
        ]
        let query = fields.map { "\($0)=\($1)" }.joined(separator: "&")
        return "\(Self.scheme)://\(Self.action)?\(query)"
    }

    // MARK: - Decoding

    /// Parses and validates a scanned payload. Used to pin the format in
    /// tests; Android implements the same rules.
    static func decode(_ text: String) throws(PairingError) -> PairingPayload {
        let prefix = "\(scheme)://\(action)?"
        guard text.hasPrefix(prefix) else { throw .invalidPayload }
        let query = text.dropFirst(prefix.count)

        var values: [String: String] = [:]
        for pair in query.split(separator: "&", omittingEmptySubsequences: false) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty else { throw .invalidPayload }
            let key = String(parts[0])
            guard values[key] == nil else { throw .invalidPayload }
            values[key] = String(parts[1])
        }

        guard let v = values["v"], let version = decimal(v, max: Int.max), version == currentVersion,
              let sidText = values["sid"], sidText.count == 36, sidText == sidText.lowercased(),
              let sessionId = UUID(uuidString: sidText),
              let hostText = values["host"], let host = percentDecode(hostText),
              let portText = values["port"], let port = decimal(portText, max: Int(UInt16.max)),
              let pkText = values["pk"], let publicKey = base64URLDecode(pkText),
              let expText = values["exp"], let exp = decimal(expText, max: Int.max)
        else { throw .invalidPayload }

        let endpoint: PairingEndpoint
        do {
            endpoint = try PairingEndpoint(host: host, port: UInt16(port))
        } catch {
            throw .invalidPayload
        }
        // The endpoint trims whitespace; a host that needed trimming is not
        // one we would have encoded.
        guard endpoint.host == host else { throw .invalidPayload }

        return try PairingPayload(
            version: version,
            sessionId: sessionId,
            endpoint: endpoint,
            publicKey: publicKey,
            expiresAt: Date(timeIntervalSince1970: TimeInterval(exp))
        )
    }

    // MARK: - Private

    private static let unreserved = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~".utf8)

    private static func percentEncode(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            if unreserved.contains(byte) {
                out.append(Character(Unicode.Scalar(byte)))
            } else {
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }

    /// Strict inverse of `percentEncode`: rejects unescaped reserved
    /// characters, lowercase hex, and escapes of unreserved characters, so
    /// every host has exactly one valid encoding.
    private static func percentDecode(_ text: String) -> String? {
        var bytes: [UInt8] = []
        var iterator = Array(text.utf8).makeIterator()
        while let byte = iterator.next() {
            if unreserved.contains(byte) {
                bytes.append(byte)
            } else if byte == UInt8(ascii: "%") {
                guard let hi = iterator.next(), let lo = iterator.next(),
                      let value = UInt8(String(decoding: [hi, lo], as: UTF8.self), radix: 16),
                      String(format: "%02X", value).utf8.elementsEqual([hi, lo]),
                      !unreserved.contains(value)
                else { return nil }
                bytes.append(value)
            } else {
                return nil
            }
        }
        return String(validating: bytes, as: UTF8.self)
    }

    /// Plain ASCII decimal without sign or leading zeros, at most `max`.
    private static func decimal(_ text: String, max: Int) -> Int? {
        guard !text.isEmpty, text.count <= 19,
              text.utf8.allSatisfy({ $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }),
              text == "0" || !text.hasPrefix("0"),
              let value = Int(text), value <= max
        else { return nil }
        return value
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Decodes unpadded base64url and requires a 32-byte result whose
    /// canonical encoding is exactly `text`.
    private static func base64URLDecode(_ text: String) -> Data? {
        let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)
        guard text.utf8.allSatisfy(alphabet.contains) else { return nil }
        var base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let data = Data(base64Encoded: base64),
              data.count == publicKeyLength,
              base64URLEncode(data) == text
        else { return nil }
        return data
    }
}
