import Foundation
import Synchronization

/// Creates and tracks QR pairing sessions and drives their state machine.
///
/// Responsibilities:
/// - create sessions with an id and an expiry time,
/// - look up sessions,
/// - enforce legal `PairingState` transitions, single use and expiry,
/// - validate what a device reports about itself.
///
/// It is the validator for sessions: every action checks the id, the time
/// and the state in one locked step. A session is valid only while
/// `expiresAt - now > 0`, by this Mac's clock.
///
/// Used by `PairingService`; views should not call this directly.
nonisolated final class PairingSessionManager: Sendable {
    static let defaultTimeToLive: TimeInterval = 120
    /// The least time users get to compare the codes after a phone arrived.
    static let approvalTime: TimeInterval = 60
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
    func createSession(endpoint: PairingEndpoint, localPublicKey: Data) throws(PairingError) -> PairingSession {
        guard timeToLive > 0 else { throw .invalidTimeToLive }
        let createdAt = now()
        let session = PairingSession(
            createdAt: createdAt,
            expiresAt: createdAt.addingTimeInterval(timeToLive),
            endpoint: endpoint,
            localPublicKey: localPublicKey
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

    /// A phone finished the Noise handshake and named this session:
    /// `waitingForDevice → exchangingKeys → verifying`.
    ///
    /// The session must be unexpired and unused. Invalid input fails it for good.
    @discardableResult
    func receiveRemoteDevice(
        sessionId: UUID,
        remoteDeviceId: String,
        remotePublicKey: Data,
        remoteDetails: DeviceDetails,
        verificationCode: String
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
                guard DeviceIdentity.isValidPublicKey(remotePublicKey), remotePublicKey != session.localPublicKey else {
                    throw .invalidRemotePublicKey
                }
                session.remoteDeviceId = deviceId
                session.remoteDetails = details
                session.remotePublicKey = remotePublicKey
                session.verificationCode = verificationCode
                // The code was scanned in time. Comparing takes a moment too.
                session.expiresAt = max(session.expiresAt, now().addingTimeInterval(Self.approvalTime))
                try Self.transition(&session, to: .verifying)
            } catch {
                Self.fail(&session, reason: error)
                throw error
            }
            return session
        }
    }

    /// This Mac's user approved: `verifying → approved`.
    @discardableResult
    func approve(sessionId: UUID) throws(PairingError) -> PairingSession {
        try sessions.updateValue(forKey: sessionId, ifMissing: .sessionNotFound(sessionId)) { (session) throws(PairingError) in
            try ensureNotExpired(&session)
            try Self.transition(&session, to: .approved)
            return session
        }
    }

    /// The phone's user confirmed the code, before or after this Mac's user.
    @discardableResult
    func confirmFromPhone(sessionId: UUID) throws(PairingError) -> PairingSession {
        try sessions.updateValue(forKey: sessionId, ifMissing: .sessionNotFound(sessionId)) { (session) throws(PairingError) in
            try ensureNotExpired(&session)
            guard session.state == .verifying || session.state == .approved else {
                throw .invalidStateTransition(from: session.state, to: .approved)
            }
            session.phoneConfirmed = true
            return session
        }
    }

    /// Both users approved and the phone saved this Mac: checks the time once
    /// more, runs `store`, then `approved → paired`. The session is consumed.
    ///
    /// An expired session throws `sessionExpired` and `store` never runs. The
    /// time is not checked again after `store`: a stored device must not end
    /// up with an expired session.
    @discardableResult
    func complete(
        sessionId: UUID, store: (PairingSession) throws(PairingError) -> Void
    ) throws(PairingError) -> PairingSession {
        let approved = try sessions.updateValue(forKey: sessionId, ifMissing: .sessionNotFound(sessionId)) { (session) throws(PairingError) in
            try ensureNotExpired(&session)
            guard session.isApprovedByBoth else { throw .invalidStateTransition(from: session.state, to: .paired) }
            return session
        }
        try store(approved)
        return try sessions.updateValue(forKey: sessionId, ifMissing: .sessionNotFound(sessionId)) { (session) throws(PairingError) in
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
        expireIfNeeded(&session)
        if session.state == .expired { throw .sessionExpired }
    }

    /// Returns `true` if the session just became expired.
    @discardableResult
    private func expireIfNeeded(_ session: inout PairingSession) -> Bool {
        guard !session.state.isCompleted, session.isExpired(at: now()) else { return false }
        session.state = .expired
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
    }

    private static func validateDeviceId(_ id: String) throws(PairingError) -> String {
        guard DeviceIdentifier.isValid(id) else { throw .invalidRemoteDeviceId }
        return id
    }
}
