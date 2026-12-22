import Foundation
import Testing
@testable import orbynx_mac

@Suite("PairingSession")
struct PairingSessionTests {
    @Test func endpointValidation() throws {
        let endpoint = try PairingEndpoint(host: " 192.168.1.10 ", port: 47000)
        TestLog.log("endpoint = \(endpoint.host):\(endpoint.port)")
        #expect(endpoint.host == "192.168.1.10")
        #expect(throws: PairingError.invalidEndpoint) { try PairingEndpoint(host: "", port: 47000) }
        #expect(throws: PairingError.invalidEndpoint) { try PairingEndpoint(host: "   ", port: 47000) }
        #expect(throws: PairingError.invalidEndpoint) { try PairingEndpoint(host: "mac.local", port: 0) }
    }

    @Test func newSessionHasNoRemoteData() throws {
        let now = Date()
        let session = PairingSession(
            createdAt: now,
            expiresAt: now.addingTimeInterval(60),
            endpoint: try PairingEndpoint(host: "mac.local", port: 47000),
            localPublicKey: DeviceIdentity.generate().publicKeyData
        )
        TestLog.log("sessionId = \(session.sessionId), localPublicKey = \(TestLog.hex(session.localPublicKey))")
        #expect(session.state == .waitingForDevice)
        #expect(session.verificationCode == nil)
        #expect(session.remoteDeviceId == nil)
        #expect(session.remotePublicKey == nil)
    }

    @Test func isValidOnlyWhileTimeIsLeft() throws {
        let now = Date()
        let session = PairingSession(
            createdAt: now,
            expiresAt: now.addingTimeInterval(60),
            endpoint: try PairingEndpoint(host: "mac.local", port: 47000),
            localPublicKey: DeviceIdentity.generate().publicKeyData
        )
        #expect(!session.isExpired(at: now.addingTimeInterval(59.999)))
        #expect(session.isExpired(at: now.addingTimeInterval(60)))
    }
}
