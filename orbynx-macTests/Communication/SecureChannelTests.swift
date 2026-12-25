import Foundation
import OrbynxNoise
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// `SecureChannel` over loopback TCP, with the real Noise library on both ends.
@Suite("SecureChannel", .timeLimit(.minutes(1)))
struct SecureChannelTests {
    let mac = try! OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
    let phone = try! OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())

    /// The two ends of a TCP connection. Neither is started.
    private func connectedPair() async throws -> (listener: TCPListener, mac: TCPConnection, phone: TCPConnection) {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        let phoneEnd = try TCPConnection(host: "127.0.0.1", port: port)
        try await phoneEnd.start()
        var iterator = listener.connections.makeAsyncIterator()
        return (listener, try #require(await iterator.next()), phoneEnd)
    }

    /// The Mac's channel, and the phone's bare Noise session, which can send
    /// bytes that `SecureChannel` never would.
    private func channelAndRawPhone() async throws -> (listener: TCPListener, channel: SecureChannel, phone: TCPConnection, session: NoiseSession) {
        let (listener, macEnd, phoneEnd) = try await connectedPair()
        async let channel = SecureChannel.respond(on: macEnd, identity: mac)
        let handshake = try Handshake.initiator(identity: phone, remotePublicKey: mac.publicKey(), config: defaultNoiseConfig())
        try await phoneEnd.send(handshake.writeMessage())
        try handshake.readMessage(message: await phoneEnd.receive(timeout: .seconds(5)))
        try await phoneEnd.send(handshake.writeMessage())
        return (listener, try await channel, phoneEnd, try NoiseSession(handshake: handshake))
    }

    /// The error of `body`, or nil if it succeeded.
    private func failure(_ body: () async throws -> Void) async -> SecureChannelError? {
        do { try await body(); return nil } catch { return error as? SecureChannelError }
    }

    private func isClosed(_ connection: TCPConnection) async -> Bool {
        do { _ = try await connection.receive(timeout: .seconds(5)); return false } catch { return error == .connectionClosed }
    }

    @Test func bothSidesAuthenticateAndExchangeMessages() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        defer { listener.stop() }
        async let dialing = SecureChannel.initiate(
            on: TCPConnection(host: "127.0.0.1", port: port), identity: phone, remotePublicKey: mac.publicKey()
        )
        var iterator = listener.connections.makeAsyncIterator()
        let macSide = try await SecureChannel.respond(on: #require(await iterator.next()), identity: mac)
        let phoneSide = try await dialing
        defer { macSide.close(); phoneSide.close() }

        #expect(macSide.remotePublicKey == phone.publicKey())
        #expect(phoneSide.remotePublicKey == mac.publicKey())
        #expect(macSide.verificationCode == phoneSide.verificationCode)
        #expect(macSide.verificationCode.wholeMatch(of: /[0-9]{6}/) != nil)

        let toMac: [PeerMessage.Content] = [.pairRequest(.init(sessionId: UUID(), device: PeerMessageTests.phone)), .pairConfirm(.init()), .pairStored(.init())]
        for message in toMac { try await phoneSide.send(message) }
        for message in toMac { #expect(try await macSide.receive(timeout: .seconds(5)) == message) }
        try await macSide.send(.pairAccept(.init()))
        #expect(try await phoneSide.receive(timeout: .seconds(5)) == .pairAccept(.init()))
    }

    @Test func aPhoneExpectingAnotherMacIsRefused() async throws {
        let (listener, macEnd, phoneEnd) = try await connectedPair()
        defer { listener.stop(); phoneEnd.close() }
        let otherMac = try OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
        let handshake = try Handshake.initiator(identity: phone, remotePublicKey: otherMac.publicKey(), config: defaultNoiseConfig())
        try await phoneEnd.send(handshake.writeMessage())

        #expect(await failure { _ = try await SecureChannel.respond(on: macEnd, identity: mac) } == .handshakeFailed)
        #expect(await isClosed(phoneEnd))
    }

    @Test(arguments: [1, 80, 65_535])
    func bytesThatAreNotAHandshakeAreRefused(count: Int) async throws {
        let (listener, macEnd, phoneEnd) = try await connectedPair()
        defer { listener.stop(); phoneEnd.close() }
        try await phoneEnd.send(Data(repeating: 7, count: count))

        #expect(await failure { _ = try await SecureChannel.respond(on: macEnd, identity: mac) } == .handshakeFailed)
        #expect(await isClosed(phoneEnd))
    }

    @Test func aPhoneThatLeavesDuringTheHandshakeIsReported() async throws {
        let (listener, macEnd, phoneEnd) = try await connectedPair()
        defer { listener.stop() }
        phoneEnd.close()
        #expect(await failure { _ = try await SecureChannel.respond(on: macEnd, identity: mac) } == .network(.connectionClosed))
    }

    @Test func anAlteredMessageEndsTheChannel() async throws {
        let (listener, channel, phoneEnd, session) = try await channelAndRawPhone()
        defer { listener.stop(); phoneEnd.close() }
        var ciphertext = try session.encrypt(plaintext: PeerMessage.Content.pairConfirm(.init()).encoded())
        ciphertext[ciphertext.startIndex] ^= 1
        try await phoneEnd.send(ciphertext)

        #expect(await failure { _ = try await channel.receive(timeout: .seconds(5)) } == .sessionFailed)
        #expect(await isClosed(phoneEnd))
    }

    @Test func aReplayedMessageEndsTheChannel() async throws {
        let (listener, channel, phoneEnd, session) = try await channelAndRawPhone()
        defer { listener.stop(); phoneEnd.close() }
        let ciphertext = try session.encrypt(plaintext: PeerMessage.Content.pairConfirm(.init()).encoded())
        try await phoneEnd.send(ciphertext)
        try await phoneEnd.send(ciphertext)

        #expect(try await channel.receive(timeout: .seconds(5)) == .pairConfirm(.init()))
        #expect(await failure { _ = try await channel.receive(timeout: .seconds(5)) } == .sessionFailed)
        #expect(await isClosed(phoneEnd))
    }

    @Test func anUnknownMessageEndsTheChannel() async throws {
        let (listener, channel, phoneEnd, session) = try await channelAndRawPhone()
        defer { listener.stop(); phoneEnd.close() }
        // Field 15, which doesn't exist.
        try await phoneEnd.send(session.encrypt(plaintext: Data([0x7A, 0x00])))

        #expect(await failure { _ = try await channel.receive(timeout: .seconds(5)) } == .unexpectedMessage)
        #expect(await isClosed(phoneEnd))
    }

    @Test func aSilentPhoneTimesOut() async throws {
        let (listener, channel, phoneEnd, _) = try await channelAndRawPhone()
        defer { listener.stop(); phoneEnd.close() }

        #expect(await failure { _ = try await channel.receive(timeout: .milliseconds(200)) } == .network(.timedOut))
        #expect(await failure { try await channel.send(.pairAccept(.init())) } != nil)
    }
}
