import CryptoKit
import Foundation
import Observation

/// Runs the pairing flow on the Mac. The UI and the network layer talk to
/// this type. They do not call `PairingSessionManager` directly.
///
/// Flow:
///
///     startPairing ──► waitingForDevice  (show QR code)
///     handleIncomingPairing ──► verifying (ask the user)
///     approvePairing ──► device stored as trusted, then paired
///     rejectPairing ──► failed(.rejectedByUser)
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
/// - **Approval stores the trust.** `approvePairing` adds the device to the
///   `TrustedDeviceStore` before the session becomes `paired`. If the store
///   refuses or fails, the session fails instead: a session is never
///   `paired` without a stored device.
/// - **No silent identity change.** A device that is already linked, or
///   whose id is linked with another key, or whose key is linked under
///   another id, fails in `handleIncomingPairing`, before the user is asked.
///   To pair it again, revoke it first.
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
    @ObservationIgnored private let deviceStore: TrustedDeviceStore
    @ObservationIgnored private let waitUntil: @Sendable (Date) async throws -> Void
    /// Pending expiry timer for `currentSession`. Readable for tests.
    @ObservationIgnored private(set) var expiryTask: Task<Void, Never>?

    /// - Parameters:
    ///   - deviceStore: where approved devices are stored.
    ///   - sessionManager: owns the sessions and their state machine.
    ///   - waitUntil: suspends until the given date. It must throw if the
    ///     task is cancelled. Tests inject a fake clock here.
    init(
        deviceStore: TrustedDeviceStore,
        sessionManager: PairingSessionManager = PairingSessionManager(),
        waitUntil: @escaping @Sendable (Date) async throws -> Void = PairingService.sleepUntil
    ) {
        self.deviceStore = deviceStore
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
    /// Treat everything here as untrusted network input. If the device id,
    /// public key or details are invalid, or the device conflicts with one
    /// already trusted, the session fails and cannot be reused.
    ///
    /// - Parameters:
    ///   - remotePublicKey: the device's 32-byte long-term X25519 identity
    ///     key. It is pinned in the trusted-device store on approval.
    ///   - remoteDetails: name, model, OS and kind the device reported.
    /// - Throws: `sessionNotFound` if `sessionId` is not the current session.
    ///   It is also thrown if the session has already finished. Invalid input
    ///   throws a validation or key-agreement error, and a conflict with a
    ///   trusted device throws `trustedDeviceStore`. A request for a session
    ///   that is not waiting for a device throws `invalidStateTransition`.
    @discardableResult
    func handleIncomingPairing(
        sessionId: UUID,
        remoteDeviceId: String,
        remotePublicKey: Data,
        remoteDetails: DeviceDetails
    ) throws(PairingError) -> PairingSession {
        try requireCurrent(sessionId)
        do throws(PairingError) {
            let session = try sessionManager.receiveRemoteDevice(
                sessionId: sessionId,
                remoteDeviceId: remoteDeviceId,
                remotePublicKey: remotePublicKey,
                remoteDetails: remoteDetails
            )
            do throws(TrustedDeviceStoreError) {
                try deviceStore.checkCanTrust(deviceId: remoteDeviceId, publicKey: remotePublicKey)
            } catch {
                throw failSession(sessionId, reason: .trustedDeviceStore(error))
            }
            return publish(session)
        } catch {
            refresh(sessionId)
            throw error
        }
    }

    /// The user approved the device shown for `sessionId`: it is stored as
    /// a trusted device, then the session moves to `paired` and is consumed.
    ///
    /// - Returns: the paired session, including `sharedSecret`, for the caller
    ///   that opens the secure channel. Do not keep the secret longer than
    ///   needed.
    /// - Throws: `trustedDeviceStore` if the device could not be stored. The
    ///   session then fails. Otherwise the same errors as before approval:
    ///   `sessionExpired`, `invalidStateTransition`, `sessionNotFound`.
    @discardableResult
    func approvePairing(sessionId: UUID) throws(PairingError) -> PairingSession {
        try requireCurrent(sessionId)
        do throws(PairingError) {
            let pending = try sessionManager.getSession(id: sessionId)
            guard pending.state == .verifying,
                  let deviceId = pending.remoteDeviceId,
                  let publicKey = pending.remotePublicKey?.rawRepresentation,
                  let details = pending.remoteDetails
            else {
                throw pending.state == .expired
                    ? PairingError.sessionExpired
                    : PairingError.invalidStateTransition(from: pending.state, to: .paired)
            }

            do throws(TrustedDeviceStoreError) {
                try deviceStore.addTrustedDevice(id: deviceId, details: details, publicKey: publicKey)
            } catch {
                throw failSession(sessionId, reason: .trustedDeviceStore(error))
            }

            let session: PairingSession
            do throws(PairingError) {
                session = try sessionManager.approve(sessionId: sessionId)
            } catch {
                // The session ended between the check and here (it expired).
                // Undo the store write so no device is trusted without a
                // completed pairing.
                try? deviceStore.revoke(deviceId: deviceId)
                throw error
            }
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

    /// Fails the session with `reason` and returns `reason` for the caller
    /// to throw.
    private func failSession(_ sessionId: UUID, reason: PairingError) -> PairingError {
        // Throws only if the session already ended (it expired). It stays
        // completed either way.
        _ = try? sessionManager.fail(sessionId: sessionId, reason: reason)
        return reason
    }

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
