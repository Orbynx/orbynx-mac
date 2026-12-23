import Foundation
import OrbynxNoise
import Testing
@testable import orbynx_mac

/// One session with a simulated phone over loopback TCP.
@Suite("DeviceSession", .timeLimit(.minutes(1)))
struct DeviceSessionTests {
    static let mac = DeviceDescription(id: "mac-1", name: "Mac", model: "Mac15,3", os: "macOS 27.2", kind: "computer")
    private let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))

    private func channel(to phone: FakePhone) async throws -> SecureChannel {
        try await .initiate(
            on: TCPConnection(to: phone.endpoint), identity: .generate(config: defaultNoiseConfig()),
            remotePublicKey: phone.identity.publicKey()
        )
    }

    private func open(_ phone: FakePhone) async throws -> DeviceSession {
        try await .open(on: channel(to: phone), with: phone.link(in: store), thisMac: Self.mac)
    }

    @Test func aLinkedPhoneOpensASession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.name = " New name "
        let session = try await open(phone)
        #expect(phone.received == [.hello(Self.mac)])
        #expect(session.phone.name == "New name")

        let run = Task { try await session.run(pingInterval: .milliseconds(20)) }
        try await eventually("pings go on") { phone.pings >= 5 }
        run.cancel()
        try await eventually("cancelling hangs up") { phone.session == nil }
    }

    /// The right key is not enough: the phone must be the one that was linked.
    @Test func otherAnswersAreRefused() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        var wrongId = phone.details, wrongKind = phone.details, badName = phone.details
        (wrongId.id, wrongKind.kind, badName.name) = ("phone-2", "tablet", "a\nb")
        for answer in [PeerMessage.hello(wrongId), .hello(wrongKind), .hello(badName), .pong, .pairConfirm] {
            phone.answer = answer
            await #expect(throws: (any Error).self, "\(answer)") { try await open(phone) }
            try await eventually("the Mac hangs up after \(answer)") { phone.session == nil }
        }
    }

    @Test func aPhoneThatRemovedThisMacSaysSo() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.isLinked = false
        await #expect(throws: DeviceSession.Failure.notLinked) { try await open(phone) }

        phone.isLinked = true
        let session = try await open(phone)
        try await phone.session?.send(.notLinked)
        await #expect(throws: DeviceSession.Failure.notLinked) { try await session.run() }
    }

    @Test func silenceAndUnexpectedMessagesEndIt() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answersPings = false
        let silent = try await open(phone)
        await #expect {
            try await silent.run(pingInterval: .milliseconds(50), silence: .milliseconds(300))
        } throws: { error in
            // The timeout closes the connection, and a ping can notice that first.
            [.network(.timedOut), .network(.connectionClosed)].contains(error as? SecureChannelError)
        }
        for message in [PeerMessage.ping, .hello(phone.details), .pairAccept] {
            let session = try await open(phone)
            try await phone.session?.send(message)
            await #expect(throws: SecureChannelError.unexpectedMessage) { try await session.run() }
        }
    }

    @Test func reportsArriveInOrder() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let battery = BatteryStatus(level: 82, state: .charging, source: .usb)
        let screenTime = ScreenTime(access: true, days: [PeerMessageTests.day])
        phone.reports = [.battery(battery), .screenTime(screenTime)]
        let session = try await open(phone)
        var reports: [DeviceSession.Report] = []
        let run = Task { try await session.run { reports.append($0) } }
        defer { run.cancel() }
        session.subscribe()
        try await eventually("both reports") { reports.count == 2 }
        session.subscribe()
        try await eventually("asking again refreshes") { reports.count == 4 }
        #expect(reports == [.battery(battery), .screenTime(screenTime), .battery(battery), .screenTime(screenTime)])
    }

    @Test func reportsOutsideTheContractEndIt() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        for report in [PeerMessage.battery(.init(level: 101, state: .full)), .screenTime(.init(access: true, days: [PeerMessageTests.day, PeerMessageTests.day]))] {
            phone.reports = [report]
            let session = try await open(phone)
            session.subscribe()
            await #expect(throws: SecureChannelError.unexpectedMessage) { try await session.run() }
        }
    }

    // MARK: - Files

    private static let page = Page(items: [PeerMessageTests.folder, PeerMessageTests.photo], next: "x", total: 9)

    @Test func eachRequestForAFolderGetsItsOwnAnswer() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        // The second request is answered first, and once more than it was asked.
        var held: [PeerMessage] = []
        phone.answerFiles = { request in
            if request.path == "first" {
                held = [.files(.init(id: request.id, page: Self.page))]
                return []
            }
            let failure = PeerMessage.filesFailed(.init(id: request.id, reason: .noAccess))
            return [failure, failure] + held
        }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        let first = Task { try await session.files(in: "first", page: .init(limit: 5, cursor: "c")) }
        try await eventually("asked") { !held.isEmpty }
        await #expect(throws: FileListError.noAccess) { try await session.files(in: "a/b", page: .init()) }
        #expect(try await first.value == Self.page)
        #expect(phone.received.suffix(2) == [
            .listFiles(.init(id: 1, path: "first", page: .init(limit: 5, cursor: "c"))), .listFiles(.init(id: 2, path: "a/b", page: .init())),
        ])
    }

    @Test func aPhoneThatNeverAnswersTimesOut() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try await session.run(pingInterval: .milliseconds(20)) }
        defer { run.cancel() }
        await #expect(throws: FileListError.timedOut) { try await session.files(in: "", page: .init(), timeout: .milliseconds(80)) }

        phone.answerFiles = { [.files(.init(id: 1, page: Self.page)), .files(.init(id: $0.id, page: Self.page))] }
        #expect(try await session.files(in: "", page: .init()) == Self.page, "the late answer is ignored")
    }

    @Test func theEndOfTheSessionEndsEveryRequest() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try? await session.run() }
        phone.answerFiles = { [phone] _ in phone.session?.close(); return [] }
        await #expect(throws: FileListError.disconnected) { try await session.files(in: "", page: .init()) }
        await run.value
        await #expect(throws: FileListError.disconnected, "asked too late") { try await session.files(in: "", page: .init()) }
    }

    @Test func aFolderOutsideTheContractEndsTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerFiles = { [.files(.init(id: $0.id, page: .init(items: [.init(name: "a/b", kind: .file, modified: 1)], total: 1)))] }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        await #expect(throws: FileListError.disconnected) { try await session.files(in: "", page: .init()) }
        await #expect(throws: SecureChannelError.unexpectedMessage) { try await run.value }
    }

    /// Many times: hanging up too early loses the message only sometimes.
    @Test func unlinkingAlwaysReachesThePhone() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        for round in 1...30 {
            let session = try await open(phone)
            let run = Task { try? await session.run(pingInterval: .milliseconds(1)) }
            if round.isMultiple(of: 2) { try await Task.sleep(for: .milliseconds(5)) } // Otherwise before it runs.
            session.unlink()
            await run.value
            try await eventually("round \(round)") { phone.received.count { $0 == .notLinked } == round }
        }
    }
}

/// Waits up to 5 s for `condition`.
func eventually(
    _ what: Comment, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool
) async throws {
    for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
    try #require(condition(), what, sourceLocation: sourceLocation)
}
