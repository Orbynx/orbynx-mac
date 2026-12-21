import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import orbynx_mac

@Suite("PairingService")
struct PairingServiceTests {
    let clock = TestClock()
    let manager: PairingSessionManager
    let endpoint: PairingEndpoint

    init() throws {
        let clock = clock
        manager = PairingSessionManager(timeToLive: 120, now: { clock.now() })
        endpoint = try PairingEndpoint(host: "192.168.1.10", port: 47000)
    }

    /// A service whose expiry timer never fires, unless the test passes its own.
    private func makeService(
        waitUntil: @escaping @Sendable (Date) async throws -> Void = { _ in
            try await Task.sleep(for: .seconds(86_400))
        }
    ) -> PairingService {
        PairingService(sessionManager: manager, waitUntil: waitUntil)
    }

    /// Simulated Android device.
    nonisolated struct RemoteDevice: Sendable {
        let keyPair = Curve25519.KeyAgreement.PrivateKey()
        let deviceId = "android-\(UUID().uuidString)"
        var publicKeyData: Data { keyPair.publicKey.rawRepresentation }
    }

    @discardableResult
    private func connect(
        _ remote: RemoteDevice = RemoteDevice(),
        to session: PairingSession,
        via service: PairingService
    ) throws -> PairingSession {
        try service.handleIncomingPairing(
            sessionId: session.sessionId,
            remoteDeviceId: remote.deviceId,
            remotePublicKey: remote.publicKeyData
        )
    }

    // MARK: - startPairing

    @Test func startPairingPublishesWaitingSession() throws {
        let service = makeService()
        #expect(service.currentSession == nil)

        let session = try service.startPairing(endpoint: endpoint)
        TestLog.log("sessionId = \(session.sessionId), state = \(session.state)")
        #expect(session.state == .waitingForDevice)
        #expect(session.endpoint == endpoint)
        #expect(service.currentSession?.sessionId == session.sessionId)
        #expect(try manager.getSession(id: session.sessionId).state == .waitingForDevice)
        #expect(service.expiryTask != nil)
    }

    @Test func startPairingReplacesAndInvalidatesPreviousSession() throws {
        let service = makeService()
        let first = try service.startPairing(endpoint: endpoint)
        let second = try service.startPairing(endpoint: endpoint)

        #expect(first.sessionId != second.sessionId)
        #expect(service.currentSession?.sessionId == second.sessionId)
        #expect(manager.getSessions().map(\.sessionId) == [second.sessionId])
        // The QR code for the old session is dead.
        #expect(throws: PairingError.sessionNotFound(first.sessionId)) {
            try connect(to: first, via: service)
        }
    }

    @Test func startPairingPropagatesManagerErrors() throws {
        let service = PairingService(sessionManager: PairingSessionManager(timeToLive: 0))
        #expect(throws: PairingError.invalidTimeToLive) { try service.startPairing(endpoint: endpoint) }
        #expect(service.currentSession == nil)
    }

    // MARK: - handleIncomingPairing

    @Test func incomingPairingMovesToVerifyingWithoutExposingSecret() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let session = try service.startPairing(endpoint: endpoint)

        let verifying = try connect(remote, to: session, via: service)
        TestLog.log("state = \(verifying.state), remoteDeviceId = \(verifying.remoteDeviceId ?? "nil")")
        #expect(verifying.state == .verifying)
        #expect(verifying.remoteDeviceId == remote.deviceId)
        #expect(verifying.remotePublicKey?.rawRepresentation == remote.publicKeyData)
        #expect(verifying.sharedSecret == nil)
        #expect(service.currentSession?.state == .verifying)
        #expect(service.currentSession?.sharedSecret == nil)
        // The secret still exists in the manager, ready for approval.
        #expect(try manager.getSession(id: session.sessionId).sharedSecret != nil)
    }

    @Test func incomingPairingForUnknownSessionIsRejected() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        let remote = RemoteDevice()
        let bogusId = UUID()

        #expect(throws: PairingError.sessionNotFound(bogusId)) {
            try service.handleIncomingPairing(
                sessionId: bogusId,
                remoteDeviceId: remote.deviceId,
                remotePublicKey: remote.publicKeyData
            )
        }
        #expect(service.currentSession?.state == .waitingForDevice)
        #expect(service.currentSession?.sessionId == session.sessionId)
    }

    @Test func incomingPairingWhenIdleIsRejected() {
        let service = makeService()
        let remote = RemoteDevice()
        let id = UUID()
        #expect(throws: PairingError.sessionNotFound(id)) {
            try service.handleIncomingPairing(
                sessionId: id,
                remoteDeviceId: remote.deviceId,
                remotePublicKey: remote.publicKeyData
            )
        }
        #expect(service.currentSession == nil)
    }

    @Test func invalidIncomingPairingFailsAndConsumesSession() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)

        #expect(throws: PairingError.invalidRemotePublicKey) {
            try service.handleIncomingPairing(
                sessionId: session.sessionId,
                remoteDeviceId: "android-1",
                remotePublicKey: Data(repeating: 0x01, count: 31)
            )
        }
        let failed = try #require(service.currentSession)
        TestLog.log("state = \(failed.state), failure = \(String(describing: failed.failure))")
        #expect(failed.state == .failed)
        #expect(failed.failure == .invalidRemotePublicKey)
        #expect(manager.getSessions().isEmpty)
        #expect(service.expiryTask == nil)
        // A retry with valid data cannot revive the session.
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try connect(to: session, via: service)
        }
    }

    @Test func secondDeviceCannotHijackVerifyingSession() throws {
        let service = makeService()
        let first = RemoteDevice()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(first, to: session, via: service)

        #expect(throws: PairingError.invalidStateTransition(from: .verifying, to: .exchangingKeys)) {
            try connect(RemoteDevice(), to: session, via: service)
        }
        #expect(service.currentSession?.state == .verifying)
        #expect(service.currentSession?.remoteDeviceId == first.deviceId)
    }

    // MARK: - approvePairing

    @Test func approveReturnsSecretAndConsumesSession() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: session, via: service)

        let paired = try service.approvePairing(sessionId: session.sessionId)
        TestLog.log("state = \(paired.state), remoteDeviceId = \(paired.remoteDeviceId ?? "nil")")
        #expect(paired.state == .paired)
        #expect(paired.remoteDeviceId == remote.deviceId)
        let secret = try #require(paired.sharedSecret)
        TestLog.log("secret = \(TestLog.redacted(secret.withUnsafeBytes { Data($0) }))")

        // UI state shows the outcome but not the secret.
        #expect(service.currentSession?.state == .paired)
        #expect(service.currentSession?.sharedSecret == nil)
        // The session is gone from the manager and its timer is stopped.
        #expect(manager.getSessions().isEmpty)
        #expect(service.expiryTask == nil)
    }

    @Test func approvedSessionCannotBeReplayed() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)
        try service.approvePairing(sessionId: session.sessionId)

        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try connect(to: session, via: service)
        }
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.rejectPairing(sessionId: session.sessionId)
        }
        #expect(service.currentSession?.state == .paired)
    }

    @Test func approveBeforeDeviceConnectsIsRejected() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        #expect(throws: PairingError.invalidStateTransition(from: .waitingForDevice, to: .paired)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
        #expect(service.currentSession?.state == .waitingForDevice)
    }

    @Test func approveForDifferentSessionIsRejected() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)
        let other = UUID()

        #expect(throws: PairingError.sessionNotFound(other)) {
            try service.approvePairing(sessionId: other)
        }
        #expect(service.currentSession?.state == .verifying)
    }

    // MARK: - rejectPairing

    @Test func rejectFailsAndConsumesSession() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)

        let rejected = try service.rejectPairing(sessionId: session.sessionId)
        TestLog.log("state = \(rejected.state), failure = \(String(describing: rejected.failure))")
        #expect(rejected.state == .failed)
        #expect(rejected.failure == .rejectedByUser)
        #expect(rejected.sharedSecret == nil)
        #expect(service.currentSession?.failure == .rejectedByUser)
        #expect(manager.getSessions().isEmpty)
        #expect(service.expiryTask == nil)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
    }

    // MARK: - cancelPairing

    @Test func cancelWhileWaitingReturnsToIdle() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        let timer = try #require(service.expiryTask)

        service.cancelPairing()
        #expect(service.currentSession == nil)
        #expect(manager.getSessions().isEmpty)
        #expect(timer.isCancelled)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try connect(to: session, via: service)
        }
    }

    @Test func cancelWhileVerifyingDiscardsPendingApproval() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)

        service.cancelPairing()
        #expect(service.currentSession == nil)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
    }

    @Test func cancelAfterCompletionClearsOutcome() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)
        try service.rejectPairing(sessionId: session.sessionId)

        service.cancelPairing()
        #expect(service.currentSession == nil)
    }

    @Test func cancelWhenIdleIsNoOp() {
        let service = makeService()
        service.cancelPairing()
        #expect(service.currentSession == nil)
    }

    // MARK: - Expiry

    @Test func expiryTimerExpiresSessionAtDeadline() async throws {
        let clock = clock
        let service = makeService(waitUntil: { deadline in
            clock.advance(by: deadline.timeIntervalSince(clock.now()))
        })
        let session = try service.startPairing(endpoint: endpoint)
        let timer = try #require(service.expiryTask)

        await timer.value
        let expired = try #require(service.currentSession)
        TestLog.log("after timer state = \(expired.state)")
        #expect(expired.state == .expired)
        #expect(manager.getSessions().isEmpty)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try connect(to: session, via: service)
        }
    }

    @Test func expiryTimerRechecksIfWokenBeforeDeadline() async throws {
        let clock = clock
        let calls = Mutex(0)
        let service = makeService(waitUntil: { deadline in
            // First wake-up is early. The second reaches the deadline.
            let call = calls.withLock { $0 += 1; return $0 }
            if call > 1 { clock.advance(by: deadline.timeIntervalSince(clock.now())) }
        })
        try service.startPairing(endpoint: endpoint)

        await service.expiryTask?.value
        TestLog.log("waitUntil calls = \(calls.withLock { $0 })")
        #expect(calls.withLock { $0 } == 2)
        #expect(service.currentSession?.state == .expired)
    }

    @Test func expiredSessionIsDetectedOnApprovalEvenWithoutTimer() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)

        clock.advance(by: 120)
        #expect(throws: PairingError.sessionExpired) {
            try service.approvePairing(sessionId: session.sessionId)
        }
        #expect(service.currentSession?.state == .expired)
        #expect(manager.getSessions().isEmpty)
        #expect(service.expiryTask == nil)
    }

    @Test func cancelledTimerDoesNotPublish() async throws {
        let clock = clock
        let service = makeService(waitUntil: { deadline in
            clock.advance(by: deadline.timeIntervalSince(clock.now()))
        })
        try service.startPairing(endpoint: endpoint)
        let oldTimer = try #require(service.expiryTask)
        service.cancelPairing()
        #expect(oldTimer.isCancelled)

        await oldTimer.value
        #expect(service.currentSession == nil)
    }
}
