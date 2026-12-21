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
        let session = try manager.createSession(endpoint: endpoint)
        return try manager.receiveRemoteDevice(
            sessionId: session.sessionId,
            remoteDeviceId: remote.deviceId,
            remotePublicKey: remote.publicKeyData,
            remoteDetails: .sample
        )
    }

    // MARK: - Creation & lookup

    @Test func createSessionStoresSessionInCreatedState() throws {
        let session = try manager.createSession(endpoint: endpoint)
        TestLog.log("sessionId = \(session.sessionId), expiresAt = \(session.expiresAt)")
        #expect(session.state == .waitingForDevice)
        #expect(session.endpoint == endpoint)
        #expect(session.expiresAt == clock.now().addingTimeInterval(120))
        #expect(try manager.getSession(id: session.sessionId).sessionId == session.sessionId)
    }

    @Test func eachSessionHasUniqueIdAndKeyPair() throws {
        let a = try manager.createSession(endpoint: endpoint)
        clock.advance(by: 1)
        let b = try manager.createSession(endpoint: endpoint)
        TestLog.log("a.publicKey = \(TestLog.hex(a.localPublicKeyData))")
        TestLog.log("b.publicKey = \(TestLog.hex(b.localPublicKeyData))")
        #expect(a.sessionId != b.sessionId)
        #expect(a.localPublicKeyData != b.localPublicKeyData)
        #expect(manager.getSessions().map(\.sessionId) == [a.sessionId, b.sessionId])
    }

    @Test func unknownSessionThrowsNotFound() {
        let id = UUID()
        #expect(throws: PairingError.sessionNotFound(id)) { try manager.getSession(id: id) }
        #expect(throws: PairingError.sessionNotFound(id)) { try manager.approve(sessionId: id) }
    }

    @Test func nonPositiveTimeToLiveIsRejected() {
        let manager = PairingSessionManager(timeToLive: 0)
        #expect(throws: PairingError.invalidTimeToLive) { try manager.createSession(endpoint: endpoint) }
    }

    @Test func removeSessionDeletesIt() throws {
        let session = try manager.createSession(endpoint: endpoint)
        manager.removeSession(id: session.sessionId)
        #expect(throws: PairingError.sessionNotFound(session.sessionId)) {
            try manager.getSession(id: session.sessionId)
        }
    }

    // MARK: - Happy path

    @Test func fullPairingFlowReachesPaired() throws {
        let remote = RemoteDevice()
        let session = try manager.createSession(endpoint: endpoint)
        TestLog.log("state = \(session.state)")
        #expect(session.state == .waitingForDevice)

        let verifying = try manager.receiveRemoteDevice(
            sessionId: session.sessionId,
            remoteDeviceId: remote.deviceId,
            remotePublicKey: remote.publicKeyData,
            remoteDetails: .sample
        )
        TestLog.log("state = \(verifying.state), remoteDeviceId = \(verifying.remoteDeviceId ?? "nil")")
        #expect(verifying.state == .verifying)
        #expect(verifying.remoteDeviceId == remote.deviceId)
        #expect(verifying.remotePublicKey?.rawRepresentation == remote.publicKeyData)
        #expect(verifying.sharedSecret != nil)

        let paired = try manager.approve(sessionId: session.sessionId)
        TestLog.log("state = \(paired.state)")
        #expect(paired.state == .paired)
        #expect(try manager.getSession(id: session.sessionId).state == .paired)
    }

    @Test func bothSidesDeriveTheSameSharedSecret() throws {
        let remote = RemoteDevice()
        let session = try sessionInVerifying(remote: remote)
        let macSecret = try #require(session.sharedSecret)

        // What Android computes independently from the QR's public key and
        // sessionId, using the pairing derivation parameters.
        let salt = withUnsafeBytes(of: session.sessionId.uuid) { Data($0) }
        let androidSecret = try KeyAgreement.deriveSymmetricKey(
            privateKey: remote.keyPair,
            publicKey: session.localKeyPair.publicKey,
            salt: salt,
            info: Data("orbynx/pairing/v1".utf8)
        )
        let macBytes = macSecret.withUnsafeBytes { Data($0) }
        let androidBytes = androidSecret.withUnsafeBytes { Data($0) }
        TestLog.log("mac secret     = \(TestLog.redacted(macBytes))")
        TestLog.log("android secret = \(TestLog.redacted(androidBytes))")
        #expect(macBytes == androidBytes)
        #expect(macBytes.count == 32)
    }

    @Test func sameDeviceGetsDifferentSecretPerSession() throws {
        let remote = RemoteDevice()
        let first = try #require(try sessionInVerifying(remote: remote).sharedSecret)
        let second = try #require(try sessionInVerifying(remote: remote).sharedSecret)
        #expect(first != second)
    }

    @Test func keyAgreementErrorsMapToPairingErrors() {
        #expect(PairingError(KeyAgreementError.invalidPublicKey) == .invalidRemotePublicKey)
        #expect(PairingError(KeyAgreementError.agreementFailed) == .keyAgreementFailed)
    }

    // MARK: - Invalid transitions & reuse

    @Test func cannotApproveBeforeKeyExchange() throws {
        let session = try manager.createSession(endpoint: endpoint)
        #expect(throws: PairingError.invalidStateTransition(from: .waitingForDevice, to: .paired)) {
            try manager.approve(sessionId: session.sessionId)
        }
        #expect(try manager.getSession(id: session.sessionId).state == .waitingForDevice)
    }

    @Test func pairedSessionCannotBeReused() throws {
        let session = try sessionInVerifying()
        try manager.approve(sessionId: session.sessionId)
        let intruder = RemoteDevice()
        #expect(throws: PairingError.invalidStateTransition(from: .paired, to: .exchangingKeys)) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: intruder.deviceId,
                remotePublicKey: intruder.publicKeyData,
                remoteDetails: .sample
            )
        }
        #expect(throws: PairingError.invalidStateTransition(from: .paired, to: .paired)) {
            try manager.approve(sessionId: session.sessionId)
        }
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
                remoteDetails: .sample
            )
        }
        #expect(try manager.getSession(id: session.sessionId).remoteDeviceId == first.deviceId)
    }

    // MARK: - Rejection & failure

    @Test func rejectFailsSessionAndClearsSecret() throws {
        let session = try sessionInVerifying()
        let rejected = try manager.reject(sessionId: session.sessionId)
        TestLog.log("state = \(rejected.state), failure = \(String(describing: rejected.failure))")
        #expect(rejected.state == .failed)
        #expect(rejected.failure == .rejectedByUser)
        #expect(rejected.sharedSecret == nil)
        #expect(throws: PairingError.invalidStateTransition(from: .failed, to: .paired)) {
            try manager.approve(sessionId: session.sessionId)
        }
    }

    @Test(arguments: [
        Data(),
        Data(repeating: 0x01, count: 31),
        Data(repeating: 0x01, count: 33),
        Data(count: 32), // all-zero (low-order) point
    ])
    func invalidRemotePublicKeyFailsSession(key: Data) throws {
        let session = try manager.createSession(endpoint: endpoint)
        #expect(throws: (any Error).self) {
            try manager.receiveRemoteDevice(sessionId: session.sessionId, remoteDeviceId: "android-1", remotePublicKey: key, remoteDetails: .sample)
        }
        let failed = try manager.getSession(id: session.sessionId)
        TestLog.log("key(\(key.count) bytes) → state = \(failed.state), failure = \(String(describing: failed.failure))")
        #expect(failed.state == .failed)
        #expect([PairingError.invalidRemotePublicKey, .keyAgreementFailed].contains(failed.failure))
        #expect(failed.sharedSecret == nil)
        #expect(failed.remotePublicKey == nil)
    }

    @Test func reflectedLocalPublicKeyIsRejected() throws {
        let session = try manager.createSession(endpoint: endpoint)
        #expect(throws: PairingError.invalidRemotePublicKey) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: "android-1",
                remotePublicKey: session.localPublicKeyData,
                remoteDetails: .sample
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
        let session = try manager.createSession(endpoint: endpoint)
        #expect(throws: PairingError.invalidRemoteDeviceDetails) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: "android-1",
                remotePublicKey: RemoteDevice().publicKeyData,
                remoteDetails: details
            )
        }
        let failed = try manager.getSession(id: session.sessionId)
        #expect(failed.state == .failed)
        #expect(failed.failure == .invalidRemoteDeviceDetails)
        #expect(failed.remoteDetails == nil)
        #expect(failed.sharedSecret == nil)
    }

    @Test func validRemoteDetailsAreStoredTrimmed() throws {
        let session = try manager.createSession(endpoint: endpoint)
        let details = DeviceDetails(name: "  Pixel ", model: "Pixel 9", operatingSystem: "Android 16", kind: .phone)
        let verifying = try manager.receiveRemoteDevice(
            sessionId: session.sessionId,
            remoteDeviceId: "android-1",
            remotePublicKey: RemoteDevice().publicKeyData,
            remoteDetails: details
        )
        #expect(verifying.remoteDetails?.name == "Pixel")
    }

    @Test(arguments: ["", "has space", "emoji-😀", "slash/id", String(repeating: "a", count: 129)])
    func invalidRemoteDeviceIdFailsSession(deviceId: String) throws {
        let session = try manager.createSession(endpoint: endpoint)
        #expect(throws: PairingError.invalidRemoteDeviceId) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: deviceId,
                remotePublicKey: RemoteDevice().publicKeyData,
                remoteDetails: .sample
            )
        }
        let failed = try manager.getSession(id: session.sessionId)
        #expect(failed.state == .failed)
        #expect(failed.failure == .invalidRemoteDeviceId)
        #expect(failed.remoteDeviceId == nil)
    }

    // MARK: - Expiry

    @Test func sessionExpiresAfterTimeToLive() throws {
        let session = try manager.createSession(endpoint: endpoint)
        clock.advance(by: 119)
        #expect(try manager.getSession(id: session.sessionId).state == .waitingForDevice)
        clock.advance(by: 1)
        let expired = try manager.getSession(id: session.sessionId)
        TestLog.log("after 120s state = \(expired.state)")
        #expect(expired.state == .expired)
    }

    @Test func expiredSessionRejectsAllActions() throws {
        let remote = RemoteDevice()
        let session = try manager.createSession(endpoint: endpoint)
        clock.advance(by: 121)
        #expect(throws: PairingError.sessionExpired) {
            try manager.receiveRemoteDevice(
                sessionId: session.sessionId,
                remoteDeviceId: remote.deviceId,
                remotePublicKey: remote.publicKeyData,
                remoteDetails: .sample
            )
        }
        // Once marked expired, it is completed.
        #expect(throws: PairingError.invalidStateTransition(from: .expired, to: .paired)) {
            try manager.approve(sessionId: session.sessionId)
        }
        #expect(try manager.getSession(id: session.sessionId).state == .expired)
    }

    @Test func expiryDuringVerificationClearsSecretAndBlocksApproval() throws {
        let session = try sessionInVerifying()
        #expect(session.sharedSecret != nil)
        clock.advance(by: 120)
        #expect(throws: PairingError.sessionExpired) { try manager.approve(sessionId: session.sessionId) }
        let expired = try manager.getSession(id: session.sessionId)
        #expect(expired.state == .expired)
        #expect(expired.sharedSecret == nil)
    }

    @Test func pairedSessionDoesNotLaterBecomeExpired() throws {
        let session = try sessionInVerifying()
        try manager.approve(sessionId: session.sessionId)
        clock.advance(by: 1_000)
        #expect(try manager.getSession(id: session.sessionId).state == .paired)
    }

    @Test func getSessionsAppliesExpiry() throws {
        _ = try manager.createSession(endpoint: endpoint)
        clock.advance(by: 60)
        _ = try manager.createSession(endpoint: endpoint)
        clock.advance(by: 60)
        let states = manager.getSessions().map(\.state)
        TestLog.log("states = \(states)")
        #expect(states == [.expired, .waitingForDevice])
    }

    // MARK: - Concurrency

    @Test func concurrentDevicesOnlyOneWins() async throws {
        let session = try manager.createSession(endpoint: endpoint)
        let manager = manager
        let id = session.sessionId
        let successes = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    let remote = RemoteDevice()
                    return (try? manager.receiveRemoteDevice(
                        sessionId: id, remoteDeviceId: remote.deviceId, remotePublicKey: remote.publicKeyData, remoteDetails: .sample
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
