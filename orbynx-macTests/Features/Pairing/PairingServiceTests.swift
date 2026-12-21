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
    let deviceStore: TrustedDeviceStore

    init() throws {
        let clock = clock
        manager = PairingSessionManager(timeToLive: 120, now: { clock.now() })
        endpoint = try PairingEndpoint(host: "192.168.1.10", port: 47000)
        deviceStore = try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
    }

    /// A service whose expiry timer never fires, unless the test passes its own.
    private func makeService(
        waitUntil: @escaping @Sendable (Date) async throws -> Void = { _ in
            try await Task.sleep(for: .seconds(86_400))
        }
    ) -> PairingService {
        PairingService(deviceStore: deviceStore, sessionManager: manager, waitUntil: waitUntil)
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
            remotePublicKey: remote.publicKeyData,
            remoteDetails: .sample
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
        let service = PairingService(deviceStore: deviceStore, sessionManager: PairingSessionManager(timeToLive: 0))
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
                remotePublicKey: remote.publicKeyData,
                remoteDetails: .sample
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
                remotePublicKey: remote.publicKeyData,
                remoteDetails: .sample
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
                remotePublicKey: Data(repeating: 0x01, count: 31),
                remoteDetails: .sample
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

    // MARK: - Trusted-device store

    @Test func approveStoresTheDeviceAsTrusted() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let details = DeviceDetails(name: " Galaxy Tab ", model: "Galaxy Tab S10+", operatingSystem: "Android 15", kind: .tablet)
        let session = try service.startPairing(endpoint: endpoint)
        try service.handleIncomingPairing(
            sessionId: session.sessionId,
            remoteDeviceId: remote.deviceId,
            remotePublicKey: remote.publicKeyData,
            remoteDetails: details
        )
        #expect(deviceStore.devices.isEmpty, "nothing is stored before the user approves")

        try service.approvePairing(sessionId: session.sessionId)
        let stored = try #require(deviceStore.devices.first)
        TestLog.log("stored = \(stored.id) \(stored.name) \(stored.shortFingerprint)")
        #expect(deviceStore.devices.count == 1)
        #expect(stored.id == remote.deviceId)
        #expect(stored.name == "Galaxy Tab")
        #expect(stored.model == "Galaxy Tab S10+")
        #expect(stored.platform == "Android 15")
        #expect(stored.kind == .tablet)
        #expect(stored.fingerprint == DeviceIdentity.fingerprint(ofPublicKeyData: remote.publicKeyData))
        #expect(try deviceStore.authenticate(deviceId: remote.deviceId, publicKey: remote.publicKeyData) == stored)
    }

    @Test func alreadyTrustedDeviceFailsBeforeApproval() throws {
        let service = makeService()
        let remote = RemoteDevice()
        try deviceStore.addTrustedDevice(id: remote.deviceId, details: .sample, publicKey: remote.publicKeyData)
        let session = try service.startPairing(endpoint: endpoint)

        let expected = PairingError.trustedDeviceStore(.alreadyTrusted(deviceId: remote.deviceId))
        #expect(throws: expected) { try connect(remote, to: session, via: service) }
        #expect(service.currentSession?.state == .failed)
        #expect(service.currentSession?.failure == expected)
        #expect(manager.getSessions().isEmpty)
        #expect(deviceStore.devices.count == 1)
    }

    @Test func changedIdentityIsNeverAccepted() throws {
        let service = makeService()
        let original = RemoteDevice()
        try deviceStore.addTrustedDevice(id: original.deviceId, details: .sample, publicKey: original.publicKeyData)
        let session = try service.startPairing(endpoint: endpoint)

        // Same device id, new key.
        let imposter = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
        let expected = PairingError.trustedDeviceStore(.identityChanged(deviceId: original.deviceId))
        #expect(throws: expected) {
            try service.handleIncomingPairing(
                sessionId: session.sessionId,
                remoteDeviceId: original.deviceId,
                remotePublicKey: imposter,
                remoteDetails: .sample
            )
        }
        #expect(service.currentSession?.failure == expected)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
        // The pinned identity is unchanged.
        #expect(try deviceStore.authenticate(deviceId: original.deviceId, publicKey: original.publicKeyData).id == original.deviceId)
    }

    @Test func identityLinkedUnderAnotherIdFailsBeforeApproval() throws {
        let service = makeService()
        let remote = RemoteDevice()
        try deviceStore.addTrustedDevice(id: "android-old-id", details: .sample, publicKey: remote.publicKeyData)
        let session = try service.startPairing(endpoint: endpoint)

        #expect(throws: PairingError.trustedDeviceStore(.identityInUse(byDeviceId: "android-old-id"))) {
            try connect(remote, to: session, via: service)
        }
        #expect(service.currentSession?.state == .failed)
        #expect(deviceStore.devices.map(\.id) == ["android-old-id"])
    }

    @Test func storeRefusalAtApprovalFailsSession() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: session, via: service)
        // The device gets stored some other way while the user is deciding.
        try deviceStore.addTrustedDevice(id: remote.deviceId, details: .sample, publicKey: remote.publicKeyData)

        let expected = PairingError.trustedDeviceStore(.alreadyTrusted(deviceId: remote.deviceId))
        #expect(throws: expected) { try service.approvePairing(sessionId: session.sessionId) }
        #expect(service.currentSession?.state == .failed)
        #expect(service.currentSession?.failure == expected)
        #expect(service.currentSession?.sharedSecret == nil)
        #expect(manager.getSessions().isEmpty)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
    }

    @Test func expiredSessionStoresNothing() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)
        clock.advance(by: 121)

        #expect(throws: PairingError.sessionExpired) { try service.approvePairing(sessionId: session.sessionId) }
        #expect(service.currentSession?.state == .expired)
        #expect(deviceStore.devices.isEmpty)
    }

    @Test func revokedDeviceCanPairAgain() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let first = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: first, via: service)
        try service.approvePairing(sessionId: first.sessionId)

        try deviceStore.revoke(deviceId: remote.deviceId)
        let second = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: second, via: service)
        try service.approvePairing(sessionId: second.sessionId)
        #expect(deviceStore.devices.map(\.id) == [remote.deviceId])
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
        #expect(deviceStore.devices.isEmpty)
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
