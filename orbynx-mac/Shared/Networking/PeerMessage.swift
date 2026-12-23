import Foundation

/// What a device says about itself. Untrusted until validated.
nonisolated struct DeviceDescription: Codable, Equatable, Sendable {
    var id: String
    var name: String
    var model: String
    var os: String
    /// `phone` or `tablet` from Android, `computer` from a Mac.
    var kind: String
}

/// A message inside a `SecureChannel`: type (1 byte) || JSON body, empty for
/// most types. Shared contract with Android.
///
/// The `pair` messages link two devices. The others belong to a session with a
/// linked device. Each is refused in the other place.
nonisolated enum PeerMessage: Equatable, Sendable {
    nonisolated enum RejectReason: String, Codable, Sendable {
        /// A user said no, or left the pairing screen.
        case declined
        /// The session ran out. The Mac's clock decides.
        case expired
        /// Anything else, such as a changed identity.
        case refused
    }

    case pairRequest(sessionId: UUID, device: DeviceDescription) // 0x01 phone → Mac
    case pairDetails(DeviceDescription)                          // 0x02 Mac → phone
    case pairConfirm                                             // 0x03 phone → Mac: codes match
    case pairAccept                                              // 0x04 Mac → phone: codes match
    case pairStored                                              // 0x05 phone → Mac: saved
    case pairReject(RejectReason)                                // 0x06 either way

    case hello(DeviceDescription)                                // 0x10 both ways: opens a session
    case ping                                                    // 0x11 Mac → phone
    case pong                                                    // 0x12 phone → Mac
    case notLinked                                               // 0x13 either way: not trusted, or no longer

    private struct PairRequestBody: Codable { let sid: String; let device: DeviceDescription }
    private struct PairRejectBody: Codable { let reason: String }

    func encoded() throws -> Data {
        let json = JSONEncoder()
        return switch self {
        case .pairRequest(let id, let device):
            try [0x01] + json.encode(PairRequestBody(sid: id.uuidString.lowercased(), device: device))
        case .pairDetails(let device): try [0x02] + json.encode(device)
        case .pairConfirm: Data([0x03])
        case .pairAccept: Data([0x04])
        case .pairStored: Data([0x05])
        case .pairReject(let reason): try [0x06] + json.encode(PairRejectBody(reason: reason.rawValue))
        case .hello(let device): try [0x10] + json.encode(device)
        case .ping: Data([0x11])
        case .pong: Data([0x12])
        case .notLinked: Data([0x13])
        }
    }

    /// - Throws: `unexpectedMessage` for an unknown type or a malformed body.
    init(decoding data: Data) throws(SecureChannelError) {
        let json = JSONDecoder()
        let body = data.dropFirst()
        do {
            switch data.first {
            case 0x01:
                let request = try json.decode(PairRequestBody.self, from: body)
                // Lowercase only, as in the QR code.
                guard let id = UUID(uuidString: request.sid), id.uuidString.lowercased() == request.sid else { throw SecureChannelError.unexpectedMessage }
                self = .pairRequest(sessionId: id, device: request.device)
            case 0x02: self = .pairDetails(try json.decode(DeviceDescription.self, from: body))
            case 0x03: self = .pairConfirm
            case 0x04: self = .pairAccept
            case 0x05: self = .pairStored
            case 0x06:
                let reason = try json.decode(PairRejectBody.self, from: body).reason
                self = .pairReject(RejectReason(rawValue: reason) ?? .refused)
            case 0x10: self = .hello(try json.decode(DeviceDescription.self, from: body))
            case 0x11: self = .ping
            case 0x12: self = .pong
            case 0x13: self = .notLinked
            default: throw SecureChannelError.unexpectedMessage
            }
        } catch {
            throw .unexpectedMessage
        }
    }
}
