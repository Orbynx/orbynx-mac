import Foundation
import OrbynxNoise
import OrbynxProtocol

nonisolated enum SecureChannelError: Error, Equatable, Sendable {
    /// The peer does not hold the expected key, or a message was altered.
    case handshakeFailed
    /// A message could not be encrypted or decrypted.
    case sessionFailed
    /// Decrypted, but malformed or not allowed at this point.
    case unexpectedMessage
    case network(NetworkError)
}

extension SecureChannelError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .handshakeFailed: "The device couldn't prove its identity."
        case .sessionFailed: "The secure connection failed."
        case .unexpectedMessage: "The device sent something unexpected. Update Orbynx on both devices."
        case .network(let error): error.localizedDescription
        }
    }
}

/// An authenticated, encrypted connection to one device: a `NoiseSession` on
/// a `TCPConnection`.
///
/// The handshake proves which key the peer holds. It does not make that key
/// trusted: the caller checks `remotePublicKey`.
///
/// One task sends and one task receives at a time. Noise numbers its
/// messages, so they must leave in the order they were encrypted.
nonisolated final class SecureChannel: Sendable {
    let remotePublicKey: Data
    /// Six digits, the same on both devices.
    let verificationCode: String

    private let connection: TCPConnection
    private let session: NoiseSession

    private init(connection: TCPConnection, handshake: Handshake) throws {
        self.connection = connection
        remotePublicKey = try handshake.remotePublicKey()
        verificationCode = try handshake.verificationCode()
        session = try NoiseSession(handshake: handshake)
    }

    /// Answers a device that connected. In pairing, it is the Mac's side.
    static func respond(
        on connection: TCPConnection, identity: OrbynxNoise.DeviceIdentity, timeout: Duration = .seconds(10)
    ) async throws(SecureChannelError) -> SecureChannel {
        try await establish(on: connection, timeout: timeout) {
            try Handshake.responder(identity: identity, config: defaultNoiseConfig())
        }
    }

    /// Connects to the device that holds `remotePublicKey`. The Mac opens
    /// sessions with linked phones this way. In pairing, it is the phone's side.
    static func initiate(
        on connection: TCPConnection, identity: OrbynxNoise.DeviceIdentity, remotePublicKey: Data
    ) async throws(SecureChannelError) -> SecureChannel {
        try await establish(on: connection, timeout: .seconds(10)) {
            try Handshake.initiator(identity: identity, remotePublicKey: remotePublicKey, config: defaultNoiseConfig())
        }
    }

    /// Runs the three XK messages. `state()` says whose turn it is, so the
    /// same loop serves both sides. Each message must arrive within `timeout`.
    private static func establish(
        on connection: TCPConnection, timeout: Duration, _ makeHandshake: () throws -> Handshake
    ) async throws(SecureChannelError) -> SecureChannel {
        do {
            try await connection.start()
            let handshake = try makeHandshake()
            while true {
                switch handshake.state() {
                case .readyToWrite: try await connection.send(handshake.writeMessage())
                case .awaitingMessage: try handshake.readMessage(message: await connection.receive(timeout: timeout))
                case .complete: return try SecureChannel(connection: connection, handshake: handshake)
                case .failed: throw SecureChannelError.handshakeFailed
                }
            }
        } catch {
            connection.close()
            throw (error as? NetworkError).map(SecureChannelError.network) ?? .handshakeFailed
        }
    }

    func send(_ message: PeerMessage.Content) async throws(SecureChannelError) {
        do {
            try await connection.send(session.encrypt(plaintext: message.encoded()))
        } catch {
            close()
            throw (error as? NetworkError).map(SecureChannelError.network) ?? .sessionFailed
        }
    }

    func receive(timeout: Duration) async throws(SecureChannelError) -> PeerMessage.Content {
        do {
            let ciphertext = try await connection.receive(timeout: timeout)
            return try PeerMessage.Content(decoding: session.decrypt(ciphertext: ciphertext))
        } catch {
            close()
            switch error {
            case let error as NetworkError: throw .network(error)
            case let error as SecureChannelError: throw error
            default: throw .sessionFailed
            }
        }
    }

    func close() { connection.close() }
}
