import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import orbynx_mac

/// Controllable clock so expiry can be tested without sleeping.
nonisolated final class TestClock: Sendable {
    private let current = Mutex(Date(timeIntervalSince1970: 1_700_000_000))
    func now() -> Date { current.withLock { $0 } }
    func advance(by seconds: TimeInterval) { current.withLock { $0.addTimeInterval(seconds) } }
}

@Suite("PairingSessionManager")
struct PairingSessionManagerTests {
    static let macKey = DeviceIdentity.generate().publicKeyData
    let clock = TestClock()
    let manager: PairingSessionManager
    let endpoint: PairingEndpoint

    init() throws {
        let clock = clock
        manager = PairingSessionManager(timeToLive: 120, now: { clock.now() })
        endpoint = try PairingEndpoint(host: "192.168.1.10", port: 47000)
    }

    /// Simulated Android device: its own key pair and id.
    nonisolated struct RemoteDevice: Sendable {
        let keyPair = Curve25519.KeyAgreement.PrivateKey()
        let deviceId = "android-\(UUID().uuidString)"
        var publicKeyData: Data { keyPair.publicKey.rawRepresentation }
    }

    private func sessionInVerifying(remote: RemoteDevice = RemoteDevice()) throws -> PairingSession {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        return try manager.receiveRemoteDevice(
            sessionId: session.sessionId,
            remoteDeviceId: remote.deviceId,
            remotePublicKey: remote.publicKeyData,
            remoteDetails: .sample, verificationCode: "078484"
        )
    }

    private func sessionInApproved() throws -> PairingSession {
        let id = try sessionInVerifying().sessionId
        try manager.confirmFromPhone(sessionId: id)
        return try manager.approve(sessionId: id)
    }

    /// Completes the session and counts how often it stored the device.
    private func complete(_ session: PairingSession) -> (result: Result<PairingSession, PairingError>, stored: Int) {
        var stored = 0
        do throws(PairingError) {
            let paired = try manager.complete(sessionId: session.sessionId) { (_) throws(PairingError) in stored += 1 }
            return (.success(paired), stored)
        } catch {
            return (.failure(error), stored)
        }
    }

    // MARK: - Creation & lookup

    @Test func createSessionStoresSessionInCreatedState() throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        TestLog.log("sessionId = \(session.sessionId), expiresAt = \(session.expiresAt)")
        #expect(session.state == .waitingForDevice)
        #expect(session.endpoint == endpoint)
        #expect(session.expiresAt == clock.now().addingTimeInterval(120))
        #expect(try manager.getSession(id: session.sessionId).sessionId == session.sessionId)
    }

    @Test func sessionsHaveUniqueIdsAndThisMacsKey() throws {
        let a = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        clock.advance(by: 1)
        let b = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        #expect(a.sessionId != b.sessionId)
        #expect(a.localPublicKey == Self.macKey)
        #expect(b.localPublicKey == Self.macKey)
        #expect(manager.getSessions().map(\.sessionId) == [a.sessionId, b.sessionId])
    }

    @Test func unknownSessionThrowsNotFound() {
        let id = UUID()
        #expect(throws: PairingError.sessionNotFound(id)) { try manager.getSession(id: id) }
        #expect(throws: PairingError.sessionNotFound(id)) { try manager.approve(sessionId: id) }
    }

    @Test func nonPositiveTimeToLiveIsRejected() {
        let manager = PairingSessionManager(timeToLive: 0)
        #expect(throws: PairingError.invalidTimeToLive) { try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey) }
    }

    @Test func removeSessionDeletesIt() throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        manager.removeSession(id: session.sessionId)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try manager.getSession(id: session.sessionId)
        }
    }

    // MARK: - Happy path

    @Test func fullPairingFlowReachesPaired() throws {
        let remote = RemoteDevice()
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        TestLog.log("state = \(session.state)")
        #expect(session.state == .waitingForDevice)

        let verifying = try manager.receiveRemoteDevice(
            sessionId: session.sessionId,
            remoteDeviceId: remote.deviceId,
            remotePublicKey: remote.publicKeyData,
            remoteDetails: .sample, verificationCode: "078484"
        )
        TestLog.log("state = \(verifying.state), remoteDeviceId = \(verifying.remoteDeviceId ?? "nil")")
        #expect(verifying.state == .verifying)
        #expect(verifying.remoteDeviceId == remote.deviceId)
        #expect(verifying.remotePublicKey == remote.publicKeyData)
        #expect(verifying.verificationCode == "078484")

        #expect(try manager.approve(sessionId: session.sessionId).state == .approved)
        #expect(try manager.confirmFromPhone(sessionId: session.sessionId).isApprovedByBoth)
        let (result, stored) = complete(session)
        #expect(try result.get().state == .paired)
        #expect(stored == 1)
        #expect(try manager.getSession(id: session.sessionId).state == .paired)
    }

    // MARK: - Invalid transitions & reuse

    @Test func cannotApproveBeforeKeyExchange() throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        #expect(throws: PairingError.invalidStateTransition(from: .waitingForDevice, to: .approved)) {
            try manager.approve(sessionId: session.sessionId)
        }
        #expect(try manager.getSession(id: session.sessionId).state == .waitingForDevice)
    }

    @Test func pairedSessionCannotBeReused() throws {
        let session = try sessionInApproved()
        _ = complete(session)
        let intruder = RemoteDevice()
        #expect(throws: PairingError.invalidStateTransition(from: .paired, to: .exchangingKeys)) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: intruder.deviceId,
                remotePublicKey: intruder.publicKeyData,
                remoteDetails: .sample, verificationCode: "078484"
            )
        }
        #expect(throws: PairingError.invalidStateTransition(from: .paired, to: .approved)) {
            try manager.approve(sessionId: session.sessionId)
        }
        let (result, stored) = complete(session)
        #expect(result.failure == .invalidStateTransition(from: .paired, to: .paired))
        #expect(stored == 0)
        #expect(throws: PairingError.invalidStateTransition(from: .paired, to: .failed)) {
            try manager.reject(sessionId: session.sessionId)
        }
    }

    @Test func secondDeviceCannotJoinSessionInVerifying() throws {
        let first = RemoteDevice()
        let session = try sessionInVerifying(remote: first)
        let second = RemoteDevice()
        #expect(throws: PairingError.invalidStateTransition(from: .verifying, to: .exchangingKeys)) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: second.deviceId,
                remotePublicKey: second.publicKeyData,
                remoteDetails: .sample, verificationCode: "078484"
            )
        }
        #expect(try manager.getSession(id: session.sessionId).remoteDeviceId == first.deviceId)
    }

    @Test func completingNeedsApprovalFirst() throws {
        let session = try sessionInVerifying()
        let (result, stored) = complete(session)
        #expect(result.failure == .invalidStateTransition(from: .verifying, to: .paired))
        #expect(stored == 0)
        #expect(try manager.getSession(id: session.sessionId).state == .verifying)
    }

    @Test func aFailedStoreNeverLeavesAPairedSession() throws {
        let session = try sessionInApproved()
        #expect(throws: PairingError.invalidRemoteDeviceDetails) {
            try manager.complete(sessionId: session.sessionId) { (_) throws(PairingError) in throw .invalidRemoteDeviceDetails }
        }
        #expect(try manager.getSession(id: session.sessionId).state == .approved)
    }

    // MARK: - Rejection & failure

    @Test func rejectFailsSession() throws {
        let session = try sessionInVerifying()
        let rejected = try manager.reject(sessionId: session.sessionId)
        TestLog.log("state = \(rejected.state), failure = \(String(describing: rejected.failure))")
        #expect(rejected.state == .failed)
        #expect(rejected.failure == .rejectedByUser)
        #expect(throws: PairingError.invalidStateTransition(from: .failed, to: .approved)) {
            try manager.approve(sessionId: session.sessionId)
        }
    }

    @Test(arguments: [
        Data(),
        Data(repeating: 0x01, count: 31),
        Data(repeating: 0x01, count: 33),
        Data(count: 32),
        DeviceIdentityTests.lowOrderKeys[1],
    ])
    func invalidRemotePublicKeyFailsSession(key: Data) throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        #expect(throws: PairingError.invalidRemotePublicKey) {
            try manager.receiveRemoteDevice(sessionId: session.sessionId, remoteDeviceId: "android-1", remotePublicKey: key, remoteDetails: .sample, verificationCode: "078484")
        }
        let failed = try manager.getSession(id: session.sessionId)
        TestLog.log("key(\(key.count) bytes) → state = \(failed.state), failure = \(String(describing: failed.failure))")
        #expect(failed.state == .failed)
        #expect(failed.failure == .invalidRemotePublicKey)
        #expect(failed.remotePublicKey == nil)
    }

    @Test func reflectedLocalPublicKeyIsRejected() throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        #expect(throws: PairingError.invalidRemotePublicKey) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: "android-1",
                remotePublicKey: session.localPublicKey,
                remoteDetails: .sample, verificationCode: "078484"
            )
        }
        #expect(try manager.getSession(id: session.sessionId).state == .failed)
    }

    @Test(arguments: [
        DeviceDetails(name: "", model: "Pixel", operatingSystem: "Android 16", kind: .phone),
        DeviceDetails(name: "Pixel", model: "line\nbreak", operatingSystem: "Android 16", kind: .phone),
        DeviceDetails(name: "Pixel", model: "Pixel", operatingSystem: String(repeating: "x", count: 101), kind: .phone),
    ])
    func invalidRemoteDetailsFailSession(details: DeviceDetails) throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        #expect(throws: PairingError.invalidRemoteDeviceDetails) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: "android-1",
                remotePublicKey: RemoteDevice().publicKeyData,
                remoteDetails: details, verificationCode: "078484"
            )
        }
        let failed = try manager.getSession(id: session.sessionId)
        #expect(failed.state == .failed)
        #expect(failed.failure == .invalidRemoteDeviceDetails)
        #expect(failed.remoteDetails == nil)
    }

    @Test func validRemoteDetailsAreStoredTrimmed() throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        let details = DeviceDetails(name: "  Pixel ", model: "Pixel 9", operatingSystem: "Android 16", kind: .phone)
        let verifying = try manager.receiveRemoteDevice(
            sessionId: session.sessionId,
            remoteDeviceId: "android-1",
            remotePublicKey: RemoteDevice().publicKeyData,
            remoteDetails: details, verificationCode: "078484"
        )
        #expect(verifying.remoteDetails?.name == "Pixel")
    }

    @Test(arguments: ["", "has space", "emoji-😀", "slash/id", String(repeating: "a", count: 129)])
    func invalidRemoteDeviceIdFailsSession(deviceId: String) throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        #expect(throws: PairingError.invalidRemoteDeviceId) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: deviceId,
                remotePublicKey: RemoteDevice().publicKeyData,
                remoteDetails: .sample, verificationCode: "078484"
            )
        }
        let failed = try manager.getSession(id: session.sessionId)
        #expect(failed.state == .failed)
        #expect(failed.failure == .invalidRemoteDeviceId)
        #expect(failed.remoteDeviceId == nil)
    }

    // MARK: - Expiry

    @Test func sessionExpiresAfterTimeToLive() throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        clock.advance(by: 119)
        #expect(try manager.getSession(id: session.sessionId).state == .waitingForDevice)
        clock.advance(by: 1)
        let expired = try manager.getSession(id: session.sessionId)
        TestLog.log("after 120s state = \(expired.state)")
        #expect(expired.state == .expired)
    }

    @Test func expiredSessionRejectsAllActions() throws {
        let remote = RemoteDevice()
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        clock.advance(by: 121)
        #expect(throws: PairingError.sessionExpired) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: remote.deviceId,
                remotePublicKey: remote.publicKeyData,
                remoteDetails: .sample, verificationCode: "078484"
            )
        }
        // It stays expired, and every later action says so.
        #expect(throws: PairingError.sessionExpired) { try manager.approve(sessionId: session.sessionId) }
        #expect(throws: PairingError.sessionExpired) { try manager.reject(sessionId: session.sessionId) }
        #expect(complete(session).result.failure == .sessionExpired)
        #expect(try manager.getSession(id: session.sessionId).state == .expired)
    }

    @Test func expiryDuringVerificationBlocksApproval() throws {
        let session = try sessionInVerifying()
        clock.advance(by: 120)
        #expect(throws: PairingError.sessionExpired) { try manager.approve(sessionId: session.sessionId) }
        #expect(try manager.getSession(id: session.sessionId).state == .expired)
    }

    /// `expiry_time - current_time > 0` is checked again before storing.
    @Test(arguments: [(119.0, true), (120.0, false), (121.0, false)])
    func completeStoresOnlyWhileTimeIsLeft(seconds: Double, succeeds: Bool) throws {
        let session = try sessionInApproved()
        clock.advance(by: seconds)
        let (result, stored) = complete(session)
        TestLog.log("complete after \(seconds) s → \(result), stored = \(stored)")
        #expect(result.failure == (succeeds ? nil : .sessionExpired))
        #expect(stored == (succeeds ? 1 : 0))
        #expect(try manager.getSession(id: session.sessionId).state == (succeeds ? .paired : .expired))
    }

    @Test func aLateScanGetsTimeToCompareTheCodes() throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        clock.advance(by: 119)
        let remote = RemoteDevice()
        let verifying = try manager.receiveRemoteDevice(
            sessionId: session.sessionId, remoteDeviceId: remote.deviceId, remotePublicKey: remote.publicKeyData,
            remoteDetails: .sample, verificationCode: "078484"
        )
        #expect(verifying.expiresAt == clock.now().addingTimeInterval(60))
        clock.advance(by: 59)
        #expect(try manager.approve(sessionId: session.sessionId).state == .approved)
        clock.advance(by: 1)
        #expect(complete(session).result.failure == .sessionExpired)
    }

    @Test func anEarlyScanKeepsTheOriginalExpiry() throws {
        let session = try sessionInVerifying()
        #expect(session.expiresAt == clock.now().addingTimeInterval(120))
    }

    @Test func pairedSessionDoesNotLaterBecomeExpired() throws {
        let session = try sessionInApproved()
        _ = complete(session)
        clock.advance(by: 1_000)
        #expect(try manager.getSession(id: session.sessionId).state == .paired)
    }

    @Test func getSessionsAppliesExpiry() throws {
        _ = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        clock.advance(by: 60)
        _ = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        clock.advance(by: 60)
        let states = manager.getSessions().map(\.state)
        TestLog.log("states = \(states)")
        #expect(states == [.expired, .waitingForDevice])
    }

    // MARK: - Concurrency

    @Test func concurrentDevicesOnlyOneWins() async throws {
        let session = try manager.createSession(endpoint: endpoint, localPublicKey: Self.macKey)
        let manager = manager
        let id = session.sessionId
        let successes = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    let remote = RemoteDevice()
                    return (try? manager.receiveRemoteDevice(
                        sessionId: id, remoteDeviceId: remote.deviceId, remotePublicKey: remote.publicKeyData, remoteDetails: .sample, verificationCode: "078484"
                    )) != nil
                }
            }
            return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        TestLog.log("20 concurrent devices → \(successes) accepted")
        #expect(successes == 1)
        #expect(try manager.getSession(id: id).state == .verifying)
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { error } else { nil }
    }
}
