import Foundation
import Observation

/// Runs the pairing flow on the Mac. The UI and the network layer talk to
/// this type. They do not call `PairingSessionManager` directly.
///
/// Flow:
///
///     startPairing ──► waitingForDevice  (show QR code)
///     handleIncomingPairing ──► verifying (ask the user)
///     approvePairing ──► paired     |  rejectPairing ──► failed(.rejectedByUser)
///     cancelPairing at any time ──► idle (`currentSession == nil`)
///     timeout ──► expired
///
/// Guarantees:
/// - **One session at a time.** Starting a new pairing cancels the previous one.
/// - **Single use.** A finished session (paired, failed, expired) is removed
///   from the session manager. Any later message for it is rejected with
///   `sessionNotFound`.
/// - **Requests must match the current session.** Requests and approvals for
///   any other session id are rejected, so the user can only approve the
///   session they are looking at.
/// - **The secret stays out of UI state.** `currentSession` never holds the
///   shared secret. Only `approvePairing` returns it, after the user approves.
/// - **Expiry happens on time.** A timer moves the session to `expired` at
///   `expiresAt`, so the UI updates without user input. Every action also
///   checks expiry itself.
///
/// Main-actor isolated (project default) and `@Observable`, so SwiftUI views
/// can read `currentSession` directly. The network layer calls in with
/// `await`.
@Observable
final class PairingService {
    /// The session to display. It is `nil` when idle. After the session
    /// finishes, it holds the final state (paired, failed, expired) until
    /// `startPairing` or `cancelPairing` is called. `sharedSecret` is always
    /// `nil` here.
    private(set) var currentSession: PairingSession?

    @ObservationIgnored private let sessionManager: PairingSessionManager
    @ObservationIgnored private let waitUntil: @Sendable (Date) async throws -> Void
    /// Pending expiry timer for `currentSession`. Readable for tests.
    @ObservationIgnored private(set) var expiryTask: Task<Void, Never>?

    /// - Parameters:
    ///   - sessionManager: owns the sessions and their state machine.
    ///   - waitUntil: suspends until the given date. It must throw if the
    ///     task is cancelled. Tests inject a fake clock here.
    init(
        sessionManager: PairingSessionManager = PairingSessionManager(),
        waitUntil: @escaping @Sendable (Date) async throws -> Void = PairingService.sleepUntil
    ) {
        self.sessionManager = sessionManager
        self.waitUntil = waitUntil
    }

    // MARK: - Pairing flow

    /// Starts a new pairing session for the QR code. Any session still in
    /// progress is cancelled first.
    ///
    /// - Parameter endpoint: where the listener is already accepting
    ///   connections. It goes into the QR payload.
    /// - Returns: the new session in `waitingForDevice`. It carries the
    ///   session id, endpoint, ephemeral public key and expiry for the QR code.
    @discardableResult
    func startPairing(endpoint: PairingEndpoint) throws(PairingError) -> PairingSession {
        endCurrentSession()
        let session = try sessionManager.createSession(endpoint: endpoint)
        let snapshot = publish(session)
        scheduleExpiry(for: session)
        return snapshot
    }

    /// Handles a pairing request from a device that scanned the QR code.
    /// Runs key agreement and moves the session to `verifying`, where it waits
    /// for the user to approve.
    ///
    /// Treat everything here as untrusted network input. If the device id or
    /// public key is invalid, the session fails and cannot be reused.
    ///
    /// - Throws: `sessionNotFound` if `sessionId` is not the current session.
    ///   It is also thrown if the session has already finished. Invalid input
    ///   throws a validation or key-agreement error. A request for a session
    ///   that is not waiting for a device throws `invalidStateTransition`.
    @discardableResult
    func handleIncomingPairing(
        sessionId: UUID,
        remoteDeviceId: String,
        remotePublicKey: Data
    ) throws(PairingError) -> PairingSession {
        try requireCurrent(sessionId)
        do {
            let session = try sessionManager.receiveRemoteDevice(
                sessionId: sessionId,
                remoteDeviceId: remoteDeviceId,
                remotePublicKey: remotePublicKey
            )
            return publish(session)
        } catch {
            refresh(sessionId)
            throw error
        }
    }

    /// The user approved the device shown for `sessionId`. The session is
    /// consumed.
    ///
    /// - Returns: the paired session, including `sharedSecret`, for the caller
    ///   that stores the trusted device and opens the secure channel. Do not
    ///   keep the secret longer than needed.
    @discardableResult
    func approvePairing(sessionId: UUID) throws(PairingError) -> PairingSession {
        try requireCurrent(sessionId)
        do {
            let session = try sessionManager.approve(sessionId: sessionId)
            publish(session)
            return session
        } catch {
            refresh(sessionId)
            throw error
        }
    }

    /// The user declined the device shown for `sessionId`. The session
    /// moves to `failed(.rejectedByUser)` and cannot be reused.
    @discardableResult
    func rejectPairing(sessionId: UUID) throws(PairingError) -> PairingSession {
        try requireCurrent(sessionId)
        do {
            return publish(try sessionManager.reject(sessionId: sessionId))
        } catch {
            refresh(sessionId)
            throw error
        }
    }

    /// Ends the pairing flow and returns to idle (`currentSession == nil`).
    ///
    /// A session still in progress is marked failed with `.cancelled` and
    /// discarded. A session that has already finished is just cleared. If
    /// there is no session, nothing happens.
    func cancelPairing() {
        endCurrentSession()
    }

    // MARK: - Private

    /// Throws unless `sessionId` is the session currently shown.
    private func requireCurrent(_ sessionId: UUID) throws(PairingError) {
        guard currentSession?.sessionId == sessionId else {
            throw .sessionNotFound(sessionId)
        }
    }

    /// Publishes a snapshot without the shared secret. If the session has
    /// finished, also removes it from the manager and stops the expiry timer.
    @discardableResult
    private func publish(_ session: PairingSession) -> PairingSession {
        var snapshot = session
        snapshot.sharedSecret = nil
        currentSession = snapshot
        if session.state.isCompleted {
            sessionManager.removeSession(id: session.sessionId)
            stopExpiryTimer()
        }
        return snapshot
    }

    /// Re-reads the session from the manager after a failed action or when
    /// the timer fires, so the UI sees state changes such as `failed` or
    /// `expired`.
    private func refresh(_ sessionId: UUID) {
        guard currentSession?.sessionId == sessionId,
              let session = try? sessionManager.getSession(id: sessionId)
        else { return }
        publish(session)
    }

    /// Cancels any session still in progress and returns to idle.
    private func endCurrentSession() {
        stopExpiryTimer()
        guard let session = currentSession else { return }
        if !session.state.isCompleted {
            // Throws only if the session already expired or finished on its
            // own. It is removed below either way.
            _ = try? sessionManager.fail(sessionId: session.sessionId, reason: .cancelled)
        }
        sessionManager.removeSession(id: session.sessionId)
        currentSession = nil
    }

    private func scheduleExpiry(for session: PairingSession) {
        stopExpiryTimer()
        let sessionId = session.sessionId
        let deadline = session.expiresAt
        let waitUntil = waitUntil
        expiryTask = Task { [weak self] in
            // Loop in case the wait ends before the deadline, for example
            // if the wall clock was moved back.
            while true {
                do {
                    try await waitUntil(deadline)
                } catch {
                    return // cancelled
                }
                guard let self, !Task.isCancelled else { return }
                // The manager marks the session expired when it is read.
                self.refresh(sessionId)
                guard let current = self.currentSession,
                      current.sessionId == sessionId,
                      !current.state.isCompleted
                else { return }
            }
        }
    }

    private func stopExpiryTimer() {
        expiryTask?.cancel()
        expiryTask = nil
    }

    /// Default timer: sleeps until `deadline`, waking early only on cancellation.
    nonisolated static func sleepUntil(_ deadline: Date) async throws {
        let delay = max(0, deadline.timeIntervalSinceNow)
        try await Task.sleep(for: .seconds(delay))
    }
}
