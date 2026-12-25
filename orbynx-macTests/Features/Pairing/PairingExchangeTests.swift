import CryptoKit
import CoreImage
import Foundation
import OrbynxNoise
import OrbynxProtocol
import SwiftProtobuf
import SwiftUI
import Synchronization
import Testing
@testable import orbynx_mac

/// The whole pairing on the Mac: listener, Noise, exchange, service and store,
/// with a simulated phone over loopback TCP.
@Suite("PairingExchange", .timeLimit(.minutes(1)))
struct PairingExchangeTests {
    static let macDetails = DeviceDescription(id: "mac-1", name: "Mac", model: "Mac15,3", os: "macOS 26.7", kind: .computer)
    nonisolated static let phoneDetails = PeerMessageTests.phone

    let clock = TestClock()
    let mac = orbynx_mac.DeviceIdentity.generate()
    let store: TrustedDeviceStore
    let service: PairingService
    let listener: PairingListener

    init() throws {
        let clock = clock
        store = try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
        service = PairingService(
            deviceStore: store, localPublicKey: mac.publicKeyData,
            sessionManager: PairingSessionManager(now: { clock.now() }),
            waitUntil: { deadline in
                while clock.now() < deadline { try await Task.sleep(for: .milliseconds(10)) }
            }
        )
        let exchange = PairingExchange(
            service: service,
            identity: try .fromPrivateKey(privateKey: mac.privateKeyBytes, config: defaultNoiseConfig()),
            // Long enough for a main thread that all suites share.
            thisMac: Self.macDetails, replyTimeout: .seconds(2)
        )
        listener = PairingListener(port: 0, localLinkOnly: false, handle: exchange.run)
    }

    // MARK: - The simulated phone

    /// Opens the Link screen: the payload in its QR code.
    private func showCode() async throws -> PairingPayload {
        let port = try await listener.start()
        return PairingPayload(session: try service.startPairing(endpoint: PairingEndpoint(host: "127.0.0.1", port: port)))
    }

    private func newPhone() throws -> OrbynxNoise.DeviceIdentity { try .generate(config: defaultNoiseConfig()) }

    private func dial(_ code: PairingPayload, as phone: OrbynxNoise.DeviceIdentity) async throws -> SecureChannel {
        // The Mac takes one connection at a time: let the previous one end.
        #expect(try await eventually { listener.connectedPeer == nil })
        return try await .initiate(
            on: TCPConnection(host: code.endpoint.host, port: code.endpoint.port), identity: phone, remotePublicKey: code.publicKey
        )
    }

    /// Sends the pairing request and returns the Mac's answer.
    private func request(
        _ sessionId: UUID, on channel: SecureChannel, device: DeviceDescription = phoneDetails
    ) async throws -> PeerMessage.Content {
        try await channel.send(.pairRequest(.init(sessionId: sessionId, device: device)))
        return try await channel.receive(timeout: .seconds(5))
    }

    /// A phone at the point where both screens show the digits.
    private func comparing(as phone: OrbynxNoise.DeviceIdentity? = nil) async throws -> (code: PairingPayload, channel: SecureChannel) {
        let code = try await showCode()
        let channel = try await dial(code, as: phone ?? newPhone())
        #expect(try await request(code.sessionId, on: channel) == .pairDetails(Self.macDetails))
        #expect(service.currentSession?.state == .verifying)
        return (code, channel)
    }

    @discardableResult
    private func pair(_ phone: OrbynxNoise.DeviceIdentity, phoneFirst: Bool = true) async throws -> PairingPayload {
        let (code, channel) = try await comparing(as: phone)
        #expect(service.currentSession?.verificationCode == channel.verificationCode)
        if phoneFirst {
            try await channel.send(.pairConfirm(.init()))
            #expect(try await eventually { service.currentSession?.phoneConfirmed == true })
            try service.approvePairing(sessionId: code.sessionId)
        } else {
            try service.approvePairing(sessionId: code.sessionId)
            try await channel.send(.pairConfirm(.init()))
        }
        #expect(try await channel.receive(timeout: .seconds(5)) == .pairAccept(.init()))
        #expect(service.currentSession?.state == .approved, "the Mac waits until the phone has stored it")
        try await channel.send(.pairStored(.init()))
        #expect(try await eventually { service.currentSession?.state == .paired })
        return code
    }

    /// Waits up to 3 s for `condition`.
    private func eventually(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        return condition()
    }

    private func isClosed(_ channel: SecureChannel) async -> Bool {
        do { _ = try await channel.receive(timeout: .seconds(5)); return false } catch { return error == .network(.connectionClosed) }
    }

    // MARK: - Linking

    @Test(arguments: [true, false])
    func bothUsersApproveInAnyOrder(phoneFirst: Bool) async throws {
        defer { listener.stop() }
        let phone = try newPhone()
        try await pair(phone, phoneFirst: phoneFirst)

        let stored = try store.authenticate(deviceId: "phone-1", publicKey: phone.publicKey())
        #expect(store.devices == [stored])
        #expect(stored.name == "Pixel 9")
        #expect(stored.platform == "Android 17")
        // The connection has done its work.
        #expect(try await eventually { listener.connectedPeer == nil })
    }

    /// The phone's side of the flow, from the QR code as drawn on screen.
    @Test func aScannedQRCodeLinksThePhone() async throws {
        defer { listener.stop() }
        let shown = try await showCode()
        let renderer = ImageRenderer(content: QRCodeView(matrix: try QRCodeMatrix(content: shown.encoded())).frame(width: 320, height: 320))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        let text = detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
        let scanned = try PairingPayload.decode(#require(text))
        #expect(scanned.publicKey == mac.publicKeyData)

        let channel = try await dial(scanned, as: newPhone())
        #expect(channel.remotePublicKey == mac.publicKeyData)
        #expect(try await request(scanned.sessionId, on: channel) == .pairDetails(Self.macDetails))
        #expect(service.currentSession?.state == .verifying)
    }

    @Test func theSamePhoneCanLinkAgainButAnotherKeyIsRefused() async throws {
        defer { listener.stop() }
        let phone = try newPhone()
        try await pair(phone)
        try await pair(phone)
        #expect(store.devices.count == 1)

        let code = try await showCode()
        let imposter = try await dial(code, as: newPhone()) // same id, other key
        #expect(try await request(code.sessionId, on: imposter) == .pairReject(.init(reason: .refused)))
        #expect(service.currentSession?.failure == .trustedDeviceStore(.identityChanged(deviceId: "phone-1")))
        #expect(try store.authenticate(deviceId: "phone-1", publicKey: phone.publicKey()).id == "phone-1")
    }

    // MARK: - Refused requests

    @Test func aUsedCodeIsRefused() async throws {
        defer { listener.stop() }
        let phone = try newPhone()
        let code = try await pair(phone)
        #expect(try await request(code.sessionId, on: dial(code, as: phone)) == .pairReject(.init(reason: .refused)))
        #expect(service.currentSession?.state == .paired)
        #expect(store.devices.count == 1)
    }

    @Test func anUnknownSessionDoesNotUseUpTheCode() async throws {
        defer { listener.stop() }
        let code = try await showCode()
        #expect(try await request(UUID(), on: dial(code, as: newPhone())) == .pairReject(.init(reason: .expired)))
        #expect(service.currentSession?.state == .waitingForDevice)
        #expect(try await request(code.sessionId, on: dial(code, as: newPhone())) == .pairDetails(Self.macDetails))
    }

    @Test func invalidDetailsAreRefused() async throws {
        defer { listener.stop() }
        var noKind = Self.phoneDetails, computer = Self.phoneDetails, noName = Self.phoneDetails, badId = Self.phoneDetails
        (noKind.kind, computer.kind, noName.name, badId.id) = (.unspecified, .computer, "", "\n")
        for device in [noKind, computer, noName, badId] {
            let code = try await showCode()
            #expect(try await request(code.sessionId, on: dial(code, as: newPhone()), device: device) == .pairReject(.init(reason: .refused)))
            #expect(service.currentSession?.state == .failed)
        }
        #expect(store.devices.isEmpty)
    }

    @Test func thisMacsClockDecidesThatACodeExpired() async throws {
        defer { listener.stop() }
        let code = try await showCode()
        clock.advance(by: 120)
        #expect(try await request(code.sessionId, on: dial(code, as: newPhone())) == .pairReject(.init(reason: .expired)))
        #expect(service.currentSession?.state == .expired)
    }

    @Test func aSilentPhoneIsDisconnected() async throws {
        defer { listener.stop() }
        let code = try await showCode()
        let silent = try TCPConnection(host: "127.0.0.1", port: code.endpoint.port)
        try await silent.start()
        await #expect(throws: NetworkError.connectionClosed) { try await silent.receive(timeout: .seconds(5)) }

        let handshakeOnly = try await dial(code, as: newPhone())
        #expect(await isClosed(handshakeOnly))
        #expect(service.currentSession?.state == .waitingForDevice)
    }

    /// Also a request with nothing in it, or without its device.
    @Test(arguments: [
        PeerMessage.Content.pairStored(.init()), .ping(.init()), .pairRequest(.init()), .pairRequest(.with { $0.sessionID = UUID().uuidString.lowercased() }),
    ])
    func aRequestMustComeFirst(message: PeerMessage.Content) async throws {
        defer { listener.stop() }
        let channel = try await dial(showCode(), as: newPhone())
        try await channel.send(message)
        #expect(await isClosed(channel))
        #expect(service.currentSession?.state == .waitingForDevice)
    }

    // MARK: - Ending while the users compare

    @Test(arguments: [false, true])
    func declinedOnThisMac(afterPhoneConfirmed: Bool) async throws {
        defer { listener.stop() }
        let (code, channel) = try await comparing()
        if afterPhoneConfirmed {
            try await channel.send(.pairConfirm(.init()))
            #expect(try await eventually { service.currentSession?.phoneConfirmed == true })
        }
        try service.rejectPairing(sessionId: code.sessionId)
        #expect(try await channel.receive(timeout: .seconds(5)) == .pairReject(.init(reason: .declined)))
        #expect(store.devices.isEmpty)
    }

    enum PhoneExit: CaseIterable { case declines, disconnects, sendsNonsense, startsASession }

    /// The Mac's user finds out at once, also after either side confirmed.
    @Test(arguments: PhoneExit.allCases, [0, 1, 2])
    func thePhoneLeaves(_ exit: PhoneExit, confirmations: Int) async throws {
        defer { listener.stop() }
        let (code, channel) = try await comparing()
        if confirmations == 1 { try service.approvePairing(sessionId: code.sessionId) }
        if confirmations == 2 {
            try await channel.send(.pairConfirm(.init()))
            #expect(try await eventually { service.currentSession?.phoneConfirmed == true })
        }
        switch exit {
        case .declines: try await channel.send(.pairReject(.init(reason: .declined)))
        case .disconnects: channel.close()
        case .sendsNonsense: try await channel.send(.pairAccept(.init()))
        case .startsASession: try await channel.send(.hello(PeerMessageTests.phone))
        }
        #expect(try await eventually { service.currentSession?.state == .failed })
        #expect(service.currentSession?.failure == (exit == .declines ? .declinedOnPhone : .connectionLost))
        #expect(try await eventually { listener.connectedPeer == nil })
        #expect(store.devices.isEmpty)
    }

    /// Saying "stored" cannot replace this Mac's user.
    @Test(arguments: [true, false])
    func thePhoneCannotSkipApproval(confirms: Bool) async throws {
        defer { listener.stop() }
        let (_, channel) = try await comparing()
        if confirms { try await channel.send(.pairConfirm(.init())) }
        try await channel.send(.pairStored(.init()))
        #expect(try await channel.receive(timeout: .seconds(5)) == .pairReject(.init(reason: .refused)))
        #expect(service.currentSession?.state == .failed)
        #expect(store.devices.isEmpty)
    }

    /// Never "accept" after the time is up: the phone would store this Mac.
    @Test(arguments: [false, true])
    func timeRunsOutBeforeBothApprove(phoneConfirmed: Bool) async throws {
        defer { listener.stop() }
        let (code, channel) = try await comparing()
        if phoneConfirmed {
            try await channel.send(.pairConfirm(.init()))
            #expect(try await eventually { service.currentSession?.phoneConfirmed == true })
        } else {
            try service.approvePairing(sessionId: code.sessionId)
        }
        clock.advance(by: 120)
        if phoneConfirmed {
            #expect(throws: PairingError.sessionExpired) { try service.approvePairing(sessionId: code.sessionId) }
        }
        #expect(try await channel.receive(timeout: .seconds(5)) == .pairReject(.init(reason: .expired)))
        #expect(service.currentSession?.state == .expired)
        #expect(store.devices.isEmpty)
    }

    @Test func timeRunsOutBeforeThePhoneStored() async throws {
        defer { listener.stop() }
        let (code, channel) = try await comparing()
        try service.approvePairing(sessionId: code.sessionId)
        try await channel.send(.pairConfirm(.init()))
        #expect(try await channel.receive(timeout: .seconds(5)) == .pairAccept(.init()))
        clock.advance(by: 120)
        #expect(try await channel.receive(timeout: .seconds(5)) == .pairReject(.init(reason: .expired)))
        #expect(store.devices.isEmpty)
    }

    @Test func aLateScanStillLeavesAMinuteToCompare() async throws {
        defer { listener.stop() }
        let code = try await showCode()
        clock.advance(by: 119)
        let channel = try await dial(code, as: newPhone())
        #expect(try await request(code.sessionId, on: channel) == .pairDetails(Self.macDetails))
        clock.advance(by: 59)
        try await Task.sleep(for: .milliseconds(50))
        #expect(service.currentSession?.state == .verifying)
        clock.advance(by: 1)
        #expect(try await channel.receive(timeout: .seconds(5)) == .pairReject(.init(reason: .expired)))
    }

    /// The old phone must not keep the only connection.
    @Test func aNewCodeDisconnectsThePreviousPhone() async throws {
        defer { listener.stop() }
        let (_, old) = try await comparing()
        let code = try await showCode()
        #expect(try await old.receive(timeout: .seconds(5)) == .pairReject(.init(reason: .expired)))
        #expect(try await request(code.sessionId, on: dial(code, as: newPhone())) == .pairDetails(Self.macDetails))
        #expect(service.currentSession?.sessionId == code.sessionId)
    }

    @Test func leavingTheScreenEndsTheExchange() async throws {
        let (_, channel) = try await comparing()
        service.cancelPairing()
        listener.stop()
        while true { // a reject may arrive before the close
            do { _ = try await channel.receive(timeout: .seconds(5)) } catch { break }
        }
        #expect(service.currentSession == nil)
        #expect(listener.connectedPeer == nil)
        #expect(store.devices.isEmpty)
    }
}

private extension orbynx_mac.DeviceIdentity {
    nonisolated var privateKeyBytes: Data { privateKey.rawRepresentation }
}
