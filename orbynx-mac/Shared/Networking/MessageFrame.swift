import Foundation

/// Message framing on a TCP stream. Shared contract with Android.
///
///     frame = length (2 bytes, unsigned big-endian) || payload (length bytes)
///
/// - The payload is 1 to 65535 bytes. An empty frame is invalid.
/// - The 2-byte length matches the Noise Protocol's maximum message size
///   (65535 bytes) and the length prefix the Noise specification suggests
///   for stream transports, so Noise messages can use these frames as is.
/// - Golden vector: payload `"hello"` is `00 05 68 65 6c 6c 6f`
///   (`MessageFrameTests.golden`).
nonisolated enum MessageFrame {
    static let headerLength = 2
    static let maxPayloadLength = Int(UInt16.max)

    /// The frame for `payload`: its length header, then the payload.
    static func encode(_ payload: Data) throws(NetworkError) -> Data {
        let length = try validate(payloadLength: payload.count)
        var frame = Data(capacity: headerLength + length)
        frame.append(UInt8(length >> 8))
        frame.append(UInt8(length & 0xFF))
        frame.append(payload)
        return frame
    }

    /// The payload length announced by a 2-byte frame header. Untrusted
    /// input: a header for an empty payload is rejected.
    static func payloadLength(header: Data) throws(NetworkError) -> Int {
        precondition(header.count == headerLength, "a frame header is exactly \(headerLength) bytes")
        let bytes = Array(header)
        return try validate(payloadLength: Int(bytes[0]) << 8 | Int(bytes[1]))
    }

    private static func validate(payloadLength length: Int) throws(NetworkError) -> Int {
        guard length > 0 else { throw .emptyFrame }
        guard length <= maxPayloadLength else { throw .frameTooLarge(length) }
        return length
    }
}
