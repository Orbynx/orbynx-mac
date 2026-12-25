import CryptoKit
import Foundation
import OrbynxProtocol
import Synchronization
import Testing
@testable import orbynx_mac

@Suite("PairingService")
struct PairingServiceTests {
    static let macKey = DeviceIdentity.generate().publicKeyData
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
        PairingService(deviceStore: deviceStore, localPublicKey: Self.macKey, sessionManager: manager, waitUntil: waitUntil)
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
            remoteDetails: .sample, verificationCode: "078484"
        )
    }

    /// Both users approve and the phone reports that it stored this Mac.
    @discardableResult
    private func pair(_ session: PairingSession, via service: PairingService) throws -> PairingSession {
        try service.approvePairing(sessionId: session.sessionId)
        try service.confirmFromPhone(sessionId: session.sessionId)
        return try service.completePairing(sessionId: session.sessionId)
    }

    // MARK: - startPairing

    @Test func startPairingPublishesWaitingSession() throws {
        let service = makeService()
        #expect(service.currentSession == nil)

        let session = try service.startPairing(endpoint: endpoint)
        TestLog.log("sessionId = \(session.sessionId), state = \(session.state)")
        #expect(session.state == .waitingForDevice)
        #expect(session.endpoint == endpoint)
        #expect(session.localPublicKey == Self.macKey)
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
        let service = PairingService(
            deviceStore: deviceStore, localPublicKey: Self.macKey, sessionManager: PairingSessionManager(timeToLive: 0)
        )
        #expect(throws: PairingError.invalidTimeToLive) { try service.startPairing(endpoint: endpoint) }
        #expect(service.currentSession == nil)
    }

    // MARK: - handleIncomingPairing

    @Test func incomingPairingMovesToVerifying() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let session = try service.startPairing(endpoint: endpoint)

        let verifying = try connect(remote, to: session, via: service)
        TestLog.log("state = \(verifying.state), remoteDeviceId = \(verifying.remoteDeviceId ?? "nil")")
        #expect(verifying.state == .verifying)
        #expect(verifying.remoteDeviceId == remote.deviceId)
        #expect(verifying.remotePublicKey == remote.publicKeyData)
        #expect(service.currentSession?.state == .verifying)
        #expect(service.currentSession?.verificationCode == "078484")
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
                remoteDetails: .sample, verificationCode: "078484"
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
                remoteDetails: .sample, verificationCode: "078484"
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
                remoteDetails: .sample, verificationCode: "078484"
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

    // MARK: - approvePairing and completePairing

    @Test func bothApprovalsPairAndConsumeTheSession() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: session, via: service)

        #expect(try service.approvePairing(sessionId: session.sessionId).state == .approved)
        #expect(service.currentSession?.state == .approved)
        #expect(deviceStore.devices.isEmpty, "nothing is stored before the phone confirms")
        #expect(throws: PairingError.invalidStateTransition(from: .approved, to: .paired)) {
            try service.completePairing(sessionId: session.sessionId)
        }
        try service.confirmFromPhone(sessionId: session.sessionId)
        #expect(service.currentSession?.isApprovedByBoth == true)
        #expect(deviceStore.devices.isEmpty, "nothing is stored before the phone stored this Mac")

        let paired = try service.completePairing(sessionId: session.sessionId)
        TestLog.log("state = \(paired.state), remoteDeviceId = \(paired.remoteDeviceId ?? "nil")")
        #expect(paired.state == .paired)
        #expect(paired.remoteDeviceId == remote.deviceId)
        #expect(service.currentSession?.state == .paired)
        #expect(deviceStore.devices.map(\.id) == [remote.deviceId])
        // The session is gone from the manager and its timer is stopped.
        #expect(manager.getSessions().isEmpty)
        #expect(service.expiryTask == nil)
    }

    @Test func pairedSessionCannotBeReplayed() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)
        try pair(session, via: service)

        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try connect(to: session, via: service)
        }
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.completePairing(sessionId: session.sessionId)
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
        #expect(throws: PairingError.invalidStateTransition(from: .waitingForDevice, to: .approved)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
        #expect(service.currentSession?.state == .waitingForDevice)
    }

    /// The phone alone cannot pair: this Mac's user must approve first.
    @Test func completeWithoutApprovalStoresNothing() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)
        try service.confirmFromPhone(sessionId: session.sessionId)
        #expect(service.currentSession?.isApprovedByBoth == false)
        #expect(throws: PairingError.invalidStateTransition(from: .verifying, to: .paired)) {
            try service.completePairing(sessionId: session.sessionId)
        }
        #expect(service.currentSession?.state == .verifying)
        #expect(deviceStore.devices.isEmpty)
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

    @Test func pairingStoresTheDeviceAsTrusted() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let details = DeviceDetails(name: " Galaxy Tab ", model: "Galaxy Tab S10+", operatingSystem: "Android 15", kind: .tablet)
        let session = try service.startPairing(endpoint: endpoint)
        try service.handleIncomingPairing(
            sessionId: session.sessionId,
            remoteDeviceId: remote.deviceId,
            remotePublicKey: remote.publicKeyData,
            remoteDetails: details, verificationCode: "078484"
        )
        #expect(deviceStore.devices.isEmpty, "nothing is stored before the user approves")

        try pair(session, via: service)
        let stored = try #require(deviceStore.devices.first)
        TestLog.log("stored = \(stored.id) \(stored.name) \(stored.fingerprint.prefix(16))")
        #expect(deviceStore.devices.count == 1)
        #expect(stored.id == remote.deviceId)
        #expect(stored.name == "Galaxy Tab")
        #expect(stored.model == "Galaxy Tab S10+")
        #expect(stored.platform == "Android 15")
        #expect(stored.kind == .tablet)
        #expect(stored.fingerprint == DeviceIdentity.fingerprint(ofPublicKeyData: remote.publicKeyData))
        #expect(try deviceStore.authenticate(deviceId: remote.deviceId, publicKey: remote.publicKeyData) == stored)
    }

    @Test func aLinkedDeviceWithTheSameKeyCanLinkAgain() throws {
        let service = makeService()
        let remote = RemoteDevice()
        try deviceStore.addTrustedDevice(id: remote.deviceId, details: .sample, publicKey: remote.publicKeyData)
        let session = try service.startPairing(endpoint: endpoint)

        try connect(remote, to: session, via: service)
        try pair(session, via: service)
        #expect(service.currentSession?.state == .paired)
        #expect(deviceStore.devices.map(\.id) == [remote.deviceId])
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
                remoteDetails: .sample, verificationCode: "078484"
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

    @Test func storeRefusalWhenCompletingFailsSession() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: session, via: service)
        // The id gets linked with another key while the users are deciding.
        try deviceStore.addTrustedDevice(id: remote.deviceId, details: .sample, publicKey: RemoteDevice().publicKeyData)

        let expected = PairingError.trustedDeviceStore(.identityChanged(deviceId: remote.deviceId))
        #expect(throws: expected) { try pair(session, via: service) }
        #expect(service.currentSession?.state == .failed)
        #expect(service.currentSession?.failure == expected)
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

    /// Approved in time, but the phone's answer arrives too late.
    @Test func sessionThatExpiresAfterApprovalStoresNothing() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)
        try service.approvePairing(sessionId: session.sessionId)
        try service.confirmFromPhone(sessionId: session.sessionId)
        clock.advance(by: 120)

        #expect(throws: PairingError.sessionExpired) { try service.completePairing(sessionId: session.sessionId) }
        #expect(service.currentSession?.state == .expired)
        #expect(service.expiryTask == nil)
        #expect(deviceStore.devices.isEmpty)
    }

    @Test func revokedDeviceCanPairAgain() throws {
        let service = makeService()
        let remote = RemoteDevice()
        let first = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: first, via: service)
        try pair(first, via: service)

        try deviceStore.revoke(deviceId: remote.deviceId)
        let second = try service.startPairing(endpoint: endpoint)
        try connect(remote, to: second, via: service)
        try pair(second, via: service)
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
        #expect(service.currentSession?.failure == .rejectedByUser)
        #expect(deviceStore.devices.isEmpty)
        #expect(manager.getSessions().isEmpty)
        #expect(service.expiryTask == nil)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try service.approvePairing(sessionId: session.sessionId)
        }
    }

    // MARK: - confirmFromPhone

    @Test func confirmationNeedsAConnectedPhoneAndTime() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        #expect(throws: PairingError.invalidStateTransition(from: .waitingForDevice, to: .approved)) {
            try service.confirmFromPhone(sessionId: session.sessionId)
        }
        let other = UUID()
        #expect(throws: PairingError.sessionNotFound(other)) { try service.confirmFromPhone(sessionId: other) }

        try connect(to: session, via: service)
        clock.advance(by: 120)
        #expect(throws: PairingError.sessionExpired) { try service.confirmFromPhone(sessionId: session.sessionId) }
        #expect(service.currentSession?.state == .expired)
    }

    // MARK: - failPairing and rejectReason

    @Test func failPairingEndsOnlyTheCurrentUnfinishedSession() throws {
        let service = makeService()
        let session = try service.startPairing(endpoint: endpoint)
        try connect(to: session, via: service)

        service.failPairing(sessionId: UUID(), reason: .connectionLost)
        #expect(service.currentSession?.state == .verifying)
        service.failPairing(sessionId: session.sessionId, reason: .declinedOnPhone)
        #expect(service.currentSession?.failure == .declinedOnPhone)
        service.failPairing(sessionId: session.sessionId, reason: .connectionLost)
        #expect(service.currentSession?.failure == .declinedOnPhone, "the first reason stays")
    }

    @Test func rejectReasonTellsThePhoneWhatHappened() throws {
        let service = makeService()
        #expect(service.rejectReason(for: UUID()) == .expired)

        let declined = try service.startPairing(endpoint: endpoint)
        try connect(to: declined, via: service)
        try service.rejectPairing(sessionId: declined.sessionId)
        #expect(service.rejectReason(for: declined.sessionId) == .declined)

        let failed = try service.startPairing(endpoint: endpoint)
        #expect(service.rejectReason(for: declined.sessionId) == .expired, "replaced by a newer code")
        service.failPairing(sessionId: failed.sessionId, reason: .invalidRemoteDeviceId)
        #expect(service.rejectReason(for: failed.sessionId) == .refused)

        let expired = try service.startPairing(endpoint: endpoint)
        clock.advance(by: 120)
        #expect(throws: PairingError.sessionExpired) { try connect(to: expired, via: service) }
        #expect(service.rejectReason(for: expired.sessionId) == .expired)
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

    /// A late scan extends the session, so the timer must follow.
    @Test(.timeLimit(.minutes(1))) func expiryTimerFollowsTheExtendedDeadline() async throws {
        let deadlines = Mutex<[Date]>([])
        let service = makeService(waitUntil: { deadline in
            deadlines.withLock { $0.append(deadline) }
            try await Task.sleep(for: .seconds(86_400))
        })
        let start = clock.now()
        let session = try service.startPairing(endpoint: endpoint)
        let firstTimer = try #require(service.expiryTask)
        clock.advance(by: 119)
        try connect(to: session, via: service)
        #expect(firstTimer.isCancelled)

        while deadlines.withLock({ $0.last }) != start.addingTimeInterval(179) { try await Task.sleep(for: .milliseconds(5)) }
        service.cancelPairing()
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
