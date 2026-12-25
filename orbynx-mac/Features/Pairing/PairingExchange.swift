import Foundation
import Observation
import OrbynxNoise
import OrbynxProtocol

/// The Mac's side of pairing with a phone, on one connection.
///
///     Noise handshake, then encrypted:
///     phone → pairRequest    checked by `PairingService`
///     Mac   → pairDetails    both screens show the six digits
///     phone → pairConfirm    in any order with this Mac's user approving
///     Mac   → pairAccept     only when both users approved in time
///     phone → pairStored     the phone saved this Mac; now the Mac saves it
///
/// The phone saves first. If its last message is lost, the Mac does not trust
/// the phone, and scanning a new code repairs it.
///
/// `PairingService` holds all pairing state. One task passes the phone's
/// messages to it, and `run` tells the phone what the session became. So the
/// exchange ends as soon as the session does, for any reason: approved,
/// declined on either side, expired, cancelled or replaced by a new code.
struct PairingExchange {
    let service: PairingService
    let identity: OrbynxNoise.DeviceIdentity
    /// What the phone shows and stores about this Mac.
    let thisMac: DeviceDescription
    /// How long the phone may take for each handshake message and its request.
    var replyTimeout: Duration = .seconds(10)

    /// Longer than any session lasts: the session's own expiry ends the wait.
    private static let decisionTimeout: Duration = .seconds(300)

    /// Runs the exchange, and closes `connection` when it is over.
    ///
    /// - Throws: why the phone was not linked.
    func run(on connection: TCPConnection) async throws {
        let channel = try await SecureChannel.respond(on: connection, identity: identity, timeout: replyTimeout)
        defer { channel.close() }

        // Knowing the session id proves that the phone saw the QR code.
        guard case .pairRequest(let request) = try await channel.receive(timeout: replyTimeout),
              request.hasDevice, let sessionId = request.session
        else { throw SecureChannelError.unexpectedMessage }
        do {
            try accept(request.device, for: sessionId, from: channel)
        } catch {
            await sendReject(for: sessionId, on: channel)
            throw error
        }

        let reader = Task { await passMessagesToService(from: channel, sessionId: sessionId) }
        defer { reader.cancel() }
        try? await followSession(sessionId, on: channel)
        // Still open only if sending failed or this task was cancelled.
        service.failPairing(sessionId: sessionId, reason: .connectionLost)

        let session = service.currentSession.flatMap { $0.sessionId == sessionId ? $0 : nil }
        guard session?.state == .paired else {
            await sendReject(for: sessionId, on: channel)
            throw session?.failure ?? (session == nil ? .cancelled : PairingError.sessionExpired)
        }
    }

    /// Checks the session id, its time, that it was never used, and that the
    /// phone does not conflict with a linked one.
    private func accept(
        _ device: DeviceDescription, for sessionId: UUID, from channel: SecureChannel
    ) throws(PairingError) {
        guard let kind = LinkedDevice.Kind(device.kind) else {
            service.failPairing(sessionId: sessionId, reason: .invalidRemoteDeviceDetails)
            throw .invalidRemoteDeviceDetails
        }
        try service.handleIncomingPairing(
            sessionId: sessionId,
            remoteDeviceId: device.id,
            remotePublicKey: channel.remotePublicKey, // proven by the handshake, never read from a message
            remoteDetails: DeviceDetails(name: device.name, model: device.model, operatingSystem: device.os, kind: kind),
            verificationCode: channel.verificationCode
        )
    }

    /// Tells the phone about this Mac, then that both users approved. Returns
    /// when the session has ended.
    private func followSession(_ sessionId: UUID, on channel: SecureChannel) async throws {
        try await channel.send(.pairDetails(thisMac))
        var accepted = false
        for await session in Observations({ service.currentSession }) {
            guard let session, session.sessionId == sessionId, !session.state.isCompleted else { return }
            if session.isApprovedByBoth, !accepted {
                accepted = true
                try await channel.send(.pairAccept(.init()))
            }
        }
    }

    /// Returns when the phone has nothing more to say. Every way out ends the
    /// session, so this Mac's user never waits for a phone that is gone.
    private func passMessagesToService(from channel: SecureChannel, sessionId: UUID) async {
        do {
            while true {
                switch try await channel.receive(timeout: Self.decisionTimeout) {
                case .pairConfirm:
                    try service.confirmFromPhone(sessionId: sessionId)
                case .pairStored:
                    try service.completePairing(sessionId: sessionId)
                    return
                case .pairReject:
                    service.failPairing(sessionId: sessionId, reason: .declinedOnPhone)
                    return
                default:
                    throw SecureChannelError.unexpectedMessage
                }
            }
        } catch {
            service.failPairing(sessionId: sessionId, reason: .connectionLost)
        }
    }

    private func sendReject(for sessionId: UUID, on channel: SecureChannel) async {
        // The phone may be gone already.
        try? await channel.send(.pairReject(.init(reason: service.rejectReason(for: sessionId))))
    }
}
