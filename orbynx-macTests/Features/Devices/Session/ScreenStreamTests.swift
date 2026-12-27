import Foundation
import OrbynxNoise
import OrbynxProtocol
import Synchronization
import Testing
@testable import orbynx_mac

/// The screen of a simulated phone in one session, over loopback TCP.
@Suite("ScreenStream", .timeLimit(.minutes(1)))
struct ScreenStreamTests {
    private let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))

    private func open(_ phone: FakePhone) async throws -> DeviceSession {
        let channel = try await SecureChannel.initiate(
            on: TCPConnection(to: phone.endpoint), identity: .generate(config: defaultNoiseConfig()), remotePublicKey: phone.identity.publicKey()
        )
        return try await .open(on: channel, with: phone.link(in: store), thisMac: DeviceSessionTests.mac)
    }

    /// Keeps the frames in memory.
    private nonisolated final class Receiver: ScreenReceiver {
        let frames = Mutex<[Data]>([])
        let starts = Mutex(0)
        /// The frame that it can't show, and why. Without a reason, it needs a new start.
        let bad: (Data, MirrorEnd?)?

        init(bad: (Data, MirrorEnd?)? = nil) { self.bad = bad }

        func start(_ video: MirrorVideo) throws(MirrorEnd) { starts.withLock { $0 += 1 } }
        func show(_ frame: Data) throws(MirrorEnd) -> Bool {
            if let bad, bad.0 == frame {
                if let end = bad.1 { throw end }
                return false
            }
            frames.withLock { $0.append(frame) }
            return true
        }
        var texts: [String] { frames.withLock { $0.map { String(decoding: $0, as: UTF8.self) } } }
    }

    private nonisolated static func video(_ id: Int32 = 1) -> PeerMessage.Content {
        var video = PeerMessageTests.screen
        video.id = id
        return .mirrorVideo(video)
    }
    private nonisolated static func frame(_ number: Int32, _ text: String, key: Bool = false, more: Bool = false, id: Int32 = 1) -> PeerMessage.Content {
        PeerMessageTests.frame(number, Data(text.utf8), key: key, more: more, id: id)
    }
    private func answers(_ phone: FakePhone) -> [PeerMessage.Content] {
        phone.received.filter { if case .mirrorFrameReceived = $0 { true } else { false } }
    }

    @Test func framesArriveWholeAndAreAnswered() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerMirror = { message in
            guard message == .startMirror(.init(id: 1)) else { return [] }
            return [
                Self.video(), Self.frame(1, "ab", key: true, more: true), .battery(.init(level: 5, state: .discharging)), Self.frame(1, "cd", key: true),
                Self.frame(2, "e"),
                // The phone was turned.
                Self.video(), Self.frame(3, "f", key: true), PeerMessageTests.ended(.stopped, id: 1),
            ]
        }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        let receiver = Receiver()
        #expect(await session.mirror(to: receiver) == .stopped)
        #expect(receiver.texts == ["abcd", "e", "f"])
        #expect(receiver.starts.withLock { $0 } == 2)
        try await eventually("answered") { answers(phone).count == 3 }
        #expect(answers(phone) == (1...3).map { .mirrorFrameReceived(.init(id: 1, number: $0, needsKey: false)) })
        #expect(!phone.received.contains(.stopMirror(.init(id: 1))), "the phone knows")
        #expect(phone.session != nil)
    }

    @Test func aFrameThatCantBeShownAsksForANewStart() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerMirror = { message in
            switch message {
            case .startMirror: [Self.video(), Self.frame(1, "a", key: true), Self.frame(2, "bad")]
            case .mirrorFrameReceived(let frame) where frame.needsKey: [Self.video(), Self.frame(3, "c", key: true), Self.frame(4, "worse")]
            default: []
            }
        }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        let receiver = Receiver(bad: (Data("bad".utf8), nil))
        let mirror = Task { await session.mirror(to: receiver) }
        try await eventually("started over") { receiver.texts == ["a", "c", "worse"] }
        #expect(answers(phone).contains(.mirrorFrameReceived(.init(id: 1, number: 2, needsKey: true))))
        mirror.cancel()
        #expect(await mirror.value == .cancelled)

        phone.answerMirror = { _ in [Self.video(2), Self.frame(1, "x", key: true, id: 2)] }
        #expect(await session.mirror(to: Receiver(bad: (Data("x".utf8), .unreadable))) == .unreadable)
        try await eventually("the phone is told to stop") { phone.received.last == .stopMirror(.init(id: 2)) }
    }

    @Test func stoppingReachesThePhoneAndLateFramesAreIgnored() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerMirror = { if case .startMirror(let start) = $0 { [Self.video(start.id), Self.frame(1, "a", key: true, id: start.id)] } else { [] } }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        let receiver = Receiver()
        let mirror = Task { await session.mirror(to: receiver) }
        try await eventually("a frame is here") { receiver.texts == ["a"] }
        mirror.cancel()
        #expect(await mirror.value == .cancelled)
        try await eventually("told") { phone.received.last == .stopMirror(.init(id: 1)) }
        // On their way, and out of order for a new video.
        for message in [Self.frame(2, "b"), Self.video(), Self.frame(9, "c"), PeerMessageTests.ended(.failed, id: 1)] {
            try await phone.session?.send(message)
        }
        let second = Receiver()
        let next = Task { await session.mirror(to: second) }
        try await eventually("the next one works") { second.texts == ["a"] }
        #expect(receiver.texts == ["a"])

        // Asking again replaces it.
        let third = Receiver()
        let last = Task { await session.mirror(to: third) }
        #expect(await next.value == .cancelled)
        try await eventually("and the third") { third.texts == ["a"] }
        phone.session?.close()
        #expect(await last.value == .disconnected)
        #expect(await session.mirror(to: Receiver()) == .disconnected, "too late")
    }

    @Test func aVideoOutsideTheContractEndsTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        var tooSmall = PeerMessageTests.screen
        (tooSmall.id, tooSmall.width) = (1, 2)
        let key = Self.frame(1, "a", key: true)
        for (index, answers) in [
            [key], [.mirrorVideo(tooSmall)], [Self.video(), Self.frame(1, "a")], [Self.video(), Self.frame(0, "a", key: true)],
            [Self.video(), Self.frame(2, "a", key: true)], [Self.video(), key, key], [Self.video(), key, Self.frame(3, "a")],
            [Self.video(), Self.frame(1, "", key: true)], [Self.video(), key, Self.video(), Self.frame(2, "b")],
            [Self.video(), Self.frame(1, "a", key: true, more: true), Self.video()], [Self.video(), Self.frame(1, "a", key: true, more: true), Self.frame(2, "b")],
            [Self.video(), PeerMessageTests.frame(1, Data(count: MirrorFrame.maxPart + 1), key: true, id: 1)],
            [Self.video()] + Array(repeating: PeerMessageTests.frame(1, Data(count: MirrorFrame.maxPart), key: true, more: true, id: 1), count: 124),
            [.startMirror(.init(id: 1))], [.stopMirror(.init(id: 1))], [.mirrorFrameReceived(.init(id: 1, number: 1, needsKey: false))],
        ].enumerated() {
            phone.answerMirror = { if case .startMirror = $0 { answers } else { [] } }
            let session = try await open(phone)
            let run = Task { try await session.run() }
            #expect(await session.mirror(to: Receiver()) == .disconnected, "\(index)")
            await #expect(throws: SecureChannelError.unexpectedMessage, "\(index)") { try await run.value }
        }
    }
}
