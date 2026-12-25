import Foundation
import OrbynxProtocol
import SwiftProtobuf

// The messages are defined in `../orbynx-shared/proto`, with their meaning and
// their limits. `cargo proto` generates the types there. The files in this
// folder add what this Mac needs: checks, limits and shorter initializers.
//
// Protocol Buffers don't know required fields. One that is missing reads as 0,
// "" or `.unspecified`, so every `isValid` must refuse those where they have no
// meaning. The generated types print their content: never log one.

/// What a `SecureChannel` sends and receives: exactly one of the messages.
///
/// The `pair` messages link two devices. The others belong to a session with a
/// linked device. Each is refused in the other place.
nonisolated extension PeerMessage {
    typealias Content = OneOf_Content
}

nonisolated extension PeerMessage.Content {
    func encoded() throws -> Data {
        var message = PeerMessage()
        message.content = self
        return try message.serializedData()
    }

    /// - Throws: `unexpectedMessage` for one that this version doesn't know, or
    ///   that is malformed.
    init(decoding data: Data) throws(SecureChannelError) {
        guard let content = try? PeerMessage(serializedBytes: data).content else { throw .unexpectedMessage }
        self = content
    }
}
