import Foundation

/// Local network address the Android app connects to after scanning the QR.
nonisolated struct PairingEndpoint: Equatable, Hashable, Sendable {
    let host: String
    let port: UInt16

    init(host: String, port: UInt16) throws(PairingError) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, port != 0 else { throw .invalidEndpoint }
        self.host = trimmed
        self.port = port
    }
}

/// A temporary, single-use pairing session.
///
/// It holds no secret: Noise keeps the keys of the encrypted connection. The
/// remote fields are `nil` until a phone finished the handshake and sent this
/// session's id.
nonisolated struct PairingSession: Sendable {
    let sessionId: UUID
    let createdAt: Date
    /// Extended once, when a phone arrives in time: see `approvalTime`.
    internal(set) var expiresAt: Date
    let endpoint: PairingEndpoint
    /// This Mac's long-term identity key, which the phone checks in the handshake.
    let localPublicKey: Data

    internal(set) var state: PairingState = .waitingForDevice
    internal(set) var remoteDeviceId: String?
    /// The key the phone proved in the handshake. Pinned on approval.
    internal(set) var remotePublicKey: Data?
    internal(set) var remoteDetails: DeviceDetails?
    /// Six digits from the handshake. Both screens show them.
    internal(set) var verificationCode: String?
    /// The phone's user confirmed the code. This Mac's user approving is the
    /// `approved` state. The two happen in any order.
    internal(set) var phoneConfirmed = false
    internal(set) var failure: PairingError?

    init(sessionId: UUID = UUID(), createdAt: Date, expiresAt: Date, endpoint: PairingEndpoint, localPublicKey: Data) {
        self.sessionId = sessionId
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.endpoint = endpoint
        self.localPublicKey = localPublicKey
    }

    var isApprovedByBoth: Bool { state == .approved && phoneConfirmed }

    /// Valid only while `expiresAt - date > 0`.
    func isExpired(at date: Date) -> Bool { expiresAt.timeIntervalSince(date) <= 0 }
}
