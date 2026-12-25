import Foundation
import OrbynxProtocol
import SwiftProtobuf
import Testing

/// The generated messages of `orbynx-shared`. The bytes come from `protoc --encode`, and Android
/// tests the same ones (`ProtocolTest`). The app doesn't use these messages yet: see
/// `docs/protobuf-plan.md`.
@Suite("Protocol")
struct ProtocolTests {
    static let hello = OrbynxProtocol.PeerMessage.with {
        $0.hello = .with {
            $0.id = "phone-1"
            $0.name = "Pixel 9"
            $0.model = "Google Pixel 9"
            $0.os = "Android 17"
            $0.kind = .phone
        }
    }
    static let ping = OrbynxProtocol.PeerMessage.with { $0.ping = .init() }

    static let vectors: [(OrbynxProtocol.PeerMessage, String)] = [
        (hello, "8201300a0770686f6e652d311207506978656c20391a0e476f6f676c6520506978656c2039220a416e64726f69642031372801"),
        (ping, "8a0100"),
    ]

    @Test("Messages match the shared vectors", arguments: vectors)
    func vectors(message: OrbynxProtocol.PeerMessage, hex: String) throws {
        let bytes: Data = try message.serializedData()
        #expect(bytes.map { String(format: "%02x", $0) }.joined() == hex)
        #expect(try OrbynxProtocol.PeerMessage(serializedBytes: bytes) == message)
    }

    @Test("A JSON message of an older app is refused")
    func json() {
        let old = Data([0x10]) + Data(#"{"id":"phone-1","name":"Pixel 9","model":"Google Pixel 9","os":"Android 17","kind":"phone"}"#.utf8)
        #expect(throws: (any Error).self) { try OrbynxProtocol.PeerMessage(serializedBytes: old) }
    }
}
