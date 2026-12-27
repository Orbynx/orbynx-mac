import Foundation
import OrbynxNoise
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("PhoneLine", .timeLimit(.minutes(1)))
struct PhoneLineTests {
    private let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
    private static let ringing = PhoneCall(id: "c1", number: "+1 555-0100", name: "Maya", state: .ringing, actions: [.answer, .decline])
    private static let devices = [CallAudio.Device(id: "e1", name: "Phone", kind: .earpiece), .init(id: "b1", name: "Buds", kind: .bluetooth)]

    /// A line with an open session, until the test ends.
    private func connected(_ phone: FakePhone, _ line: PhoneLine, _ test: () async throws -> Void) async throws {
        defer { phone.stop() }
        let session = try await DeviceSession.open(
            on: .initiate(on: TCPConnection(to: phone.endpoint), identity: .generate(config: defaultNoiseConfig()), remotePublicKey: phone.identity.publicKey()),
            with: phone.link(in: store), thisMac: DeviceSessionTests.mac
        )
        line.connected(session)
        let run = Task { try await session.run { if case .calls(let state) = $0 { line.update(state) } } }
        defer { run.cancel() }
        try await test()
    }

    /// Every command works, unless it has a failure.
    private func answer(_ failure: @escaping () -> CallResult.Failure? = { nil }) -> (PeerMessage.Content) -> [PeerMessage.Content] {
        { message in
            switch message {
            case .placeCall(let request): [.callResult(.init(request: request.request, failure: failure()))]
            case .controlCall(let request): [.callResult(.init(request: request.request, failure: failure()))]
            case .changeCallAudio(let request): [.callResult(.init(request: request.request, failure: failure()))]
            default: []
            }
        }
    }

    // MARK: - What the phone says

    @Test func theTimeOfACallDoesNotJump() throws {
        let line = PhoneLine(), now = Date(timeIntervalSince1970: 1_000)
        func update(_ seconds: Int32?, at time: TimeInterval) {
            line.update(.init(access: true, calls: [.init(id: "c1", state: .active, seconds: seconds)]), now: now.addingTimeInterval(time))
        }
        update(10, at: 0)
        #expect(line.main?.since == now.addingTimeInterval(-10))
        update(11, at: 1.9)
        #expect(line.main?.since == now.addingTimeInterval(-10), "the phone counts whole seconds")
        update(2, at: 20)
        #expect(line.main?.since == now.addingTimeInterval(18), "that is another time")
        update(nil, at: 21)
        #expect(line.main?.since == nil && line.main?.state == .active)
    }

    @Test func theCallThatRingsMattersMost() {
        let line = PhoneLine()
        let held = PhoneCall(id: "h", state: .holding), active = PhoneCall(id: "a", state: .active)
        line.update(.init(access: true, calls: [held, active, Self.ringing]))
        #expect(line.main?.id == "c1")
        line.update(.init(access: true, calls: [held, active]))
        #expect(line.main?.id == "a")
        line.update(.init(access: true, calls: [held]))
        #expect(line.main?.id == "h")
        line.update(.init(access: false, calls: [held]))
        #expect(line.calls.isEmpty && line.access == false)
    }

    // MARK: - What the user does

    @Test func answersACall() async throws {
        let phone = try await FakePhone(), line = PhoneLine()
        phone.answerCalls = answer()
        try await connected(phone, line) {
            line.update(.init(access: true, calls: [Self.ringing]))
            line.perform(.end, on: "c1") // Not possible now.
            line.perform(.answer, on: "c1")
            line.perform(.answer, on: "c1") // Pressed twice.
            try await eventually("it is asked") { phone.received.contains(.controlCall(.init(request: 1, call: "c1", action: .answer))) }
            #expect(line.pending == ["c1": .answer])
            try await phone.session?.send(.callState(.init(access: true, calls: [.init(id: "c1", state: .active, seconds: 0, actions: [.end])])))
            try await eventually("answered") { line.main?.state == .active && line.pending.isEmpty }
            #expect(phone.received.count { if case .controlCall = $0 { true } else { false } } == 1)
        }
    }

    @Test func declinesWithAText() async throws {
        let phone = try await FakePhone(), line = PhoneLine()
        var failure: CallResult.Failure?
        phone.answerCalls = answer { failure }
        phone.answerTexts = { message in
            guard case .sendText(let request) = message else { return [] }
            return [.textResult(.init(request: request.request, conversation: "3"))]
        }
        func texts() -> [String] { phone.received.compactMap { if case .sendText(let request) = $0 { "\(request.to): \(request.text)" } else { nil } } }
        try await connected(phone, line) {
            line.update(.init(access: true, calls: [Self.ringing]))
            line.decline("c1", saying: "Later")
            try await eventually("sent") { texts() == ["+15550100: Later"] && line.notice?.isProblem == false }

            // They gave up meanwhile, and still get it.
            failure = .gone
            line.update(.init(access: true, calls: [.init(id: "c2", number: "+15550101", state: .ringing, actions: [.decline])]))
            line.decline("c2", saying: "Sorry")
            try await eventually("sent too") { texts().last == "+15550101: Sorry" }

            // It still rings, so a text would be wrong.
            failure = .noAccess
            line.update(.init(access: true, calls: [.init(id: "c3", number: "+15550102", state: .ringing, actions: [.decline])]))
            line.decline("c3", saying: "No")
            try await eventually("it says so") { line.notice?.isProblem == true && line.pending.isEmpty }
            // Someone without a number can't get one.
            line.update(.init(access: true, calls: [.init(id: "c4", state: .ringing, actions: [.decline])]))
            line.decline("c4", saying: "No")
            try await Task.sleep(for: .milliseconds(50))
            #expect(texts().count == 2 && line.pending.isEmpty)
        }
    }

    @Test func aPlacedCallIsShownAtOnce() async throws {
        let phone = try await FakePhone(), line = PhoneLine(patience: .milliseconds(150))
        var failure: CallResult.Failure?
        phone.answerCalls = answer { failure }
        try await connected(phone, line) {
            line.update(.init(access: true))
            line.place("+1 555-0100", name: "Maya")
            line.place("123") // One at a time.
            #expect(line.calls.map(\.title) == ["Maya"] && line.main?.state == .dialing)
            line.update(.init(access: true, history: 1))
            #expect(line.calls.count == 1, "the phone has not started yet")
            line.update(.init(access: true, calls: [.init(id: "c1", state: .dialing)]))
            #expect(line.calls.map(\.id) == ["c1"])

            line.update(.init(access: true))
            line.place("123")
            try await eventually("it gives up") { line.calls.isEmpty && line.notice?.isProblem == true }
            line.hideNotice()
            failure = .noAccess
            line.place("124")
            try await eventually("refused") { line.calls.isEmpty && line.notice != nil }
            line.hideNotice()
            line.place("bank")
            #expect(line.calls.isEmpty && line.notice != nil, "not a number")
        }
    }

    @Test func changesTheAudio() async throws {
        let phone = try await FakePhone(), line = PhoneLine()
        var failure: CallResult.Failure?
        phone.answerCalls = answer { failure }
        try await connected(phone, line) {
            line.setMuted(true)
            line.use("b1")
            #expect(line.switchingTo == nil && phone.received.count == 1, "nothing to change")
            line.update(.init(access: true, allowsAudio: true, audio: .init(muted: false, devices: Self.devices, device: "e1")))
            line.use("e1") // It is in use.
            line.use("b1")
            #expect(line.switchingTo == "b1")
            line.setMuted(true)
            #expect(line.audio?.muted == true)
            try await eventually("asked") {
                phone.received.contains(.changeCallAudio(.init(request: 1, device: "b1"))) && phone.received.contains(.changeCallAudio(.init(request: 2, muted: true)))
            }
            try await eventually("done") { line.switchingTo == nil }
            failure = .failed
            line.setMuted(false)
            try await eventually("it stays muted") { line.audio?.muted == true && line.notice?.isProblem == true }
        }
    }

    @Test func withoutAConnectionNothingIsLeft() async throws {
        let phone = try await FakePhone(), line = PhoneLine()
        try await connected(phone, line) {
            line.update(.init(access: true, calls: [Self.ringing], allowsAudio: true, audio: .init(muted: false, devices: Self.devices)))
            let session = try await DeviceSession.open(
                on: .initiate(on: TCPConnection(to: phone.endpoint), identity: .generate(config: defaultNoiseConfig()), remotePublicKey: phone.identity.publicKey()),
                with: #require(store.devices.first), thisMac: DeviceSessionTests.mac
            )
            line.disconnected(session) // An older one, for example.
            #expect(line.calls.count == 1)
            line.connected(session)
            line.disconnected(session)
            #expect(line.calls.isEmpty && line.access == nil && line.audio == nil && !line.allowsAudio)
            line.place("123")
            #expect(line.calls.isEmpty && line.notice?.isProblem == true)
        }
    }
}
