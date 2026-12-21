import CryptoKit
import Foundation
import Synchronization

/// Creates and tracks QR pairing sessions and drives their state machine.
///
/// Responsibilities:
/// - create sessions with a fresh ephemeral X25519 key pair and expiry,
/// - look up sessions,
/// - enforce legal `PairingState` transitions and expiry,
/// - derive the session's shared secret with the remote device using
///   `KeyAgreement` (X25519 + HKDF-SHA256).
///
/// Used by `PairingService`; views should not call this directly.
///
/// Shared secret derivation (must match Android):
///   ikm  = X25519(localEphemeralPrivate, remotePublic)
///   salt = 16 raw bytes of `sessionId` (UUID)
///   info = UTF-8 "orbynx/pairing/v1"
///   out  = 32 bytes, HKDF-SHA256
nonisolated final class PairingSessionManager: Sendable {
    static let defaultTimeToLive: TimeInterval = 120
    static let sharedSecretInfo = Data("orbynx/pairing/v1".utf8)
    static let maxDeviceIdLength = DeviceIdentifier.maxLength

    private let timeToLive: TimeInterval
    private let now: @Sendable () -> Date
    private let sessions = Mutex<[UUID: PairingSession]>([:])

    init(
        timeToLive: TimeInterval = PairingSessionManager.defaultTimeToLive,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.timeToLive = timeToLive
        self.now = now
    }

    // MARK: - Sessions

    /// Creates a new session in the `waitingForDevice` state, ready for its
    /// QR code to be shown. `endpoint` must already be listening.
    func createSession(endpoint: PairingEndpoint) throws(PairingError) -> PairingSession {
        guard timeToLive > 0 else { throw .invalidTimeToLive }
        let createdAt = now()
        let session = PairingSession(
            createdAt: createdAt,
            expiresAt: createdAt.addingTimeInterval(timeToLive),
            endpoint: endpoint,
            localKeyPair: KeyAgreement.generateKeyPair()
        )
        sessions.withLock { $0[session.sessionId] = session }
        return session
    }

    /// Returns the session, marking it `expired` first if its time is up.
    func getSession(id: UUID) throws(PairingError) -> PairingSession {
        try sessions.updateValue(forKey: id, ifMissing: .sessionNotFound(id)) { (session) throws(PairingError) in
            expireIfNeeded(&session)
            return session
        }
    }

    /// All tracked sessions (oldest first), with expiry applied.
    func getSessions() -> [PairingSession] {
        sessions.withLock { all in
            for id in all.keys { expireIfNeeded(&all[id]!) }
            return all.values.sorted {
                ($0.createdAt, $0.sessionId.uuidString) < ($1.createdAt, $1.sessionId.uuidString)
            }
        }
    }

    /// Removes a session (e.g. after `PairingService` has persisted the result).
    func removeSession(id: UUID) {
        _ = sessions.withLock { $0.removeValue(forKey: id) }
    }

    // MARK: - State transitions

    /// Android connected with its identity: performs key agreement and moves
    /// `waitingForDevice → exchangingKeys → verifying`.
    ///
    /// `remotePublicKey` is the device's long-term identity key. It is used
    /// for key agreement here and pinned as the trusted identity on approval.
    ///
    /// On invalid input the session moves to `failed` and cannot be reused.
    @discardableResult
    func receiveRemoteDevice(
        sessionId: UUID,
        remoteDeviceId: String,
        remotePublicKey: Data,
        remoteDetails: DeviceDetails
    ) throws(PairingError) -> PairingSession {
        try sessions.updateValue(forKey: sessionId, ifMissing: .sessionNotFound(sessionId)) { (session) throws(PairingError) in
            try ensureNotExpired(&session)
            try Self.transition(&session, to: .exchangingKeys)
            do throws(PairingError) {
                let deviceId = try Self.validateDeviceId(remoteDeviceId)
                let details: DeviceDetails
                do throws(TrustedDeviceStoreError) {
                    details = try remoteDetails.validated()
                } catch {
                    throw .invalidRemoteDeviceDetails
                }
                let publicKey: Curve25519.KeyAgreement.PublicKey
                let secret: SymmetricKey
                do throws(KeyAgreementError) {
                    publicKey = try KeyAgreement.parsePublicKey(
                        remotePublicKey,
                        rejecting: session.localKeyPair.publicKey
                    )
                    secret = try KeyAgreement.deriveSymmetricKey(
                        privateKey: session.localKeyPair,
                        publicKey: publicKey,
                        salt: session.sessionId.rawBytes,
                        info: Self.sharedSecretInfo
                    )
                } catch {
                    throw PairingError(error)
                }
                session.remoteDeviceId = deviceId
                session.remotePublicKey = publicKey
                session.remoteDetails = details
                session.sharedSecret = secret
                try Self.transition(&session, to: .verifying)
            } catch {
                Self.fail(&session, reason: error)
                throw error
            }
            return session
        }
    }

    /// User approved: `verifying → paired`. The session is consumed.
    @discardableResult
    func approve(sessionId: UUID) throws(PairingError) -> PairingSession {
        try sessions.updateValue(forKey: sessionId, ifMissing: .sessionNotFound(sessionId)) { (session) throws(PairingError) in
            try ensureNotExpired(&session)
            try Self.transition(&session, to: .paired)
            return session
        }
    }

    /// User declined: moves to `failed` with `.rejectedByUser`.
    @discardableResult
    func reject(sessionId: UUID) throws(PairingError) -> PairingSession {
        try fail(sessionId: sessionId, reason: .rejectedByUser)
    }

    /// Aborts the session with the given reason.
    @discardableResult
    func fail(sessionId: UUID, reason: PairingError) throws(PairingError) -> PairingSession {
        try sessions.updateValue(forKey: sessionId, ifMissing: .sessionNotFound(sessionId)) { (session) throws(PairingError) in
            try ensureNotExpired(&session)
            guard session.state.canTransition(to: .failed) else {
                throw .invalidStateTransition(from: session.state, to: .failed)
            }
            Self.fail(&session, reason: reason)
            return session
        }
    }

    // MARK: - Private

    /// Marks the session `expired` if its time is up and throws
    /// `sessionExpired`. The expired state is still saved because
    /// `updateValue` writes changes back even when the body throws.
    private func ensureNotExpired(_ session: inout PairingSession) throws(PairingError) {
        if expireIfNeeded(&session) { throw .sessionExpired }
    }

    /// Returns `true` if the session just became expired.
    @discardableResult
    private func expireIfNeeded(_ session: inout PairingSession) -> Bool {
        guard !session.state.isCompleted, session.isExpired(at: now()) else { return false }
        session.state = .expired
        Self.clearSecrets(&session)
        return true
    }

    private static func transition(_ session: inout PairingSession, to next: PairingState) throws(PairingError) {
        guard session.state.canTransition(to: next) else {
            throw .invalidStateTransition(from: session.state, to: next)
        }
        session.state = next
    }

    private static func fail(_ session: inout PairingSession, reason: PairingError) {
        session.state = .failed
        session.failure = reason
        clearSecrets(&session)
    }

    private static func clearSecrets(_ session: inout PairingSession) {
        session.sharedSecret = nil
    }

    private static func validateDeviceId(_ id: String) throws(PairingError) -> String {
        guard DeviceIdentifier.isValid(id) else { throw .invalidRemoteDeviceId }
        return id
    }
}

private extension UUID {
    /// The 16 raw UUID bytes, used as the HKDF salt.
    nonisolated var rawBytes: Data {
        withUnsafeBytes(of: uuid) { Data($0) }
    }
}
