import Foundation
import Network
import Observation
import OrbynxNoise
import OrbynxProtocol
import SwiftProtobuf
import Testing
@testable import orbynx_mac

/// Connecting to simulated phones. The test says what Bonjour lists.
@Suite("DeviceConnections", .timeLimit(.minutes(1)))
final class DeviceConnectionsTests {
    @Observable final class Bonjour {
        var listed: [String: Set<NWEndpoint>] = [:]
    }

    private let bonjour = Bonjour()
    private let clock = TestClock()
    private let store: TrustedDeviceStore
    private let connections: DeviceConnections
    private let running: Task<Void, Never>
    /// Endpoints this Mac tried, in order.
    private let tried = Tried()
    final class Tried { var endpoints: [NWEndpoint] = [] }

    init() throws {
        let (bonjour, tried, clock) = (bonjour, tried, clock)
        store = try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true), now: { clock.now() })
        let identity = try OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
        let connections = DeviceConnections(
            store: store, thisMac: DeviceSessionTests.mac, sharing: Self.sharing, retryDelay: .milliseconds(100),
            endpoints: { bonjour.listed[$0.id] ?? [] }
        ) { publicKey, endpoint in
            tried.endpoints.append(endpoint)
            return try await .initiate(on: TCPConnection(to: endpoint), identity: identity, remotePublicKey: publicKey)
        }
        self.connections = connections
        running = Task { await connections.run() }
    }

    isolated deinit { running.cancel() }

    /// A file of three bytes in a folder.
    private static let sharing = MacSharing(
        state: { .with { $0.sharesFiles = true } },
        list: { .files(.init(id: $0.id, page: .init(items: [.init(name: "a.txt", kind: .file, modified: 1, size: 3)], total: 1))) },
        read: { request, send in
            for message in [
                PeerMessage.Content.fileStart(.init(id: request.id, size: 3, modified: 1)),
                .fileData(.init(id: request.id, content: Data([1, 2, 3]))), .fileEnd(.init(id: request.id))
            ] {
                guard await send(message) else { return }
            }
        }
    )

    private func status(_ id: String = "phone-1") -> LinkedDevice.Status? {
        connections.devices.first { $0.id == id }?.status
    }

    /// A linked phone that is on the network.
    private func linkedPhone(_ id: String = "phone-1") async throws -> FakePhone {
        let phone = try await FakePhone(id: id)
        try phone.link(in: store)
        bonjour.listed[id] = [phone.endpoint]
        return phone
    }

    private func connectedPhone(_ id: String = "phone-1") async throws -> FakePhone {
        let phone = try await linkedPhone(id)
        try await eventually("connected") { status(id) == .connected && phone.session != nil }
        return phone
    }

    /// Long enough for several attempts.
    private func waitForRetries() async throws { try await Task.sleep(for: .milliseconds(400)) }

    // MARK: - What the phone asks for

    @Test func aPhoneGetsTheStateAndFilesOfThisMac() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        phone.reports = [
            .watchComputer(.init()), .listFiles(.init(id: 1, path: "Work", page: .init())), .downloadFile(.init(id: 2, path: "Work/a.txt", offset: 0))
        ]
        try await eventually("the file is there") { phone.received.contains(.fileEnd(.init(id: 2))) }
        #expect(phone.received.contains(.computerState(.with { $0.sharesFiles = true })))
        #expect(phone.received.contains { if case .files(let list) = $0 { list.id == 1 && list.items.map(\.name) == ["a.txt"] } else { false } })
        #expect(phone.received.contains(.fileData(.init(id: 2, content: Data([1, 2, 3])))))
        #expect(status() == .connected)
    }

    @Test func aPhoneThatBreaksTheContractIsCutOff() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        phone.reports = [.listFiles(.init())]
        try await eventually("tried again") { phone.handshakes >= 2 }
    }

    // MARK: - Connecting

    @Test func connectsAsSoonAsThePhoneAppears() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        try phone.link(in: store, name: "Old name")
        try await waitForRetries()
        #expect(status() == .offline)
        #expect(tried.endpoints.isEmpty)

        phone.isSlow = true
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await eventually("connecting") { status() == .connecting && !phone.received.isEmpty }
        #expect(store.devices.first?.lastConnectedAt == nil)
        phone.isSlow = false
        try await eventually("connected") { status() == .connected }
        #expect(store.devices.first?.name == "Pixel 9")
        #expect(store.devices.first?.lastConnectedAt == clock.now())
    }

    @Test func aPhoneLinkedWhileItIsListedConnects() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await Task.sleep(for: .milliseconds(50))
        #expect(tried.endpoints.isEmpty, "strangers are never contacted")
        try phone.link(in: store)
        try await eventually("connected") { status() == .connected }
    }

    /// Someone else announces the phone's name.
    @Test func anImpostorNeverGetsASession() async throws {
        let phone = try await FakePhone()
        let impostor = try await FakePhone()
        defer { phone.stop(); impostor.stop() }
        try phone.link(in: store)
        bonjour.listed["phone-1"] = [impostor.endpoint]
        try await eventually("several attempts") { tried.endpoints.count >= 3 }
        #expect(status() == .offline)
        #expect(impostor.handshakes == 0)
        #expect(store.devices.first?.lastConnectedAt == nil)

        bonjour.listed["phone-1"] = [impostor.endpoint, phone.endpoint]
        try await eventually("the real one connects") { status() == .connected }
        #expect(phone.session != nil)
    }

    @Test func aPhoneThatCannotBeReachedIsTriedAgain() async throws {
        let phone = try await FakePhone()
        phone.stop()
        try phone.link(in: store)
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await eventually("several attempts") { tried.endpoints.count >= 3 }
        #expect(status() == .offline, "connecting is shown for the first attempt only")
        bonjour.listed = [:]
        try await Task.sleep(for: .milliseconds(50))
        let count = tried.endpoints.count
        try await waitForRetries()
        #expect(tried.endpoints.count == count, "a goodbye ends the attempts")
    }

    /// The phone keeps one session for each Mac: greeting it twice would end the first.
    @Test func twoWaysToOnePhoneGiveOneSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        try phone.link(in: store)
        guard case .hostPort(_, let port) = phone.endpoint else { return }
        for _ in 0..<10 {
            bonjour.listed["phone-1"] = [phone.endpoint, .hostPort(host: "localhost", port: port)]
            try await eventually("connected") { status() == .connected && phone.session != nil }
            let greetings = phone.greetings
            try await Task.sleep(for: .milliseconds(30))
            #expect(status() == .connected)
            #expect(phone.greetings == greetings, "one greeting")
            bonjour.listed = [:]
            phone.session?.close()
            try await eventually("offline") { status() == .offline }
        }
        #expect(phone.greetings == 10)
    }

    @Test func eachPhoneHasItsOwnSession() async throws {
        let first = try await connectedPhone("phone-1")
        let second = try await connectedPhone("phone-2")
        defer { first.stop(); second.stop() }
        first.stop()
        try await eventually("one left") { status("phone-1") == .offline }
        #expect(status("phone-2") == .connected)
    }

    // MARK: - While connected

    @Test func theSessionOutlivesItsBonjourEntry() async throws {
        let phone = try await connectedPhone()
        defer { phone.stop() }
        bonjour.listed = [:]
        try await waitForRetries()
        #expect(status() == .connected)
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await waitForRetries()
        #expect(phone.handshakes == 1)
    }

    @Test func aLostSessionIsOpenedAgain() async throws {
        let phone = try await connectedPhone()
        defer { phone.stop() }
        clock.advance(by: 3600)
        phone.session?.close()
        try await eventually("it ended") { status() != .connected }
        #expect(store.devices.first?.lastSeenAt == clock.now(), "last seen when it ended, not when it began")
        try await eventually("connected again") { status() == .connected && phone.handshakes == 2 }
    }

    /// The phone's app started again on another port while the session was open.
    @Test func aPhoneThatMovedDuringTheSessionIsFound() async throws {
        let phone = try await connectedPhone()
        bonjour.listed["phone-1"] = []
        phone.stop()
        try await eventually("offline") { status() == .offline }
        try await waitForRetries()
        let count = tried.endpoints.count
        try await waitForRetries()
        #expect(tried.endpoints.count == count, "it is not listed, so nobody is asked")

        let port = try await TCPListener(port: 0, localLinkOnly: false).start()
        bonjour.listed["phone-1"] = [.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)]
        try await eventually("the new place is tried") { tried.endpoints.count > count }
    }

    @Test func stoppingEndsEverySession() async throws {
        let phone = try await connectedPhone()
        defer { phone.stop() }
        running.cancel()
        await running.value
        #expect(status() == .offline)
        try await eventually("the phone notices") { phone.session == nil }
        let count = tried.endpoints.count
        try await waitForRetries()
        #expect(tried.endpoints.count == count)

        // The window opens again.
        let again = Task { [connections] in await connections.run() }
        try await eventually("connected again") { status() == .connected }
        again.cancel()
        await again.value
    }

    // MARK: - Reports

    private var device: LinkedDevice? { connections.devices.first }

    @Test func showsWhatThePhonePublishes() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.reports = [.battery(.init(level: 82, state: .charging, source: .usb)), .screenTime(.init(access: true, days: [PeerMessageTests.day]))]
        try phone.link(in: store)
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await eventually("reported") { device?.battery?.level == 82 && device?.screenTime?.days.count == 1 }

        try await phone.session?.send(.battery(.init(level: 83, state: .charging, source: .usb)))
        try await eventually("a change arrives by itself") { device?.battery?.level == 83 }

        connections.refresh("phone-1")
        try await eventually("refreshed") { phone.subscriptions == 2 && device?.battery?.level == 82 }

        bonjour.listed = [:]
        phone.session?.close()
        try await eventually("offline") { status() == .offline }
        #expect(device?.battery?.level == 82, "the last value stays")
        connections.refresh("phone-1") // Does nothing.
    }

    @Test func removingAPhoneForgetsItsReports() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.reports = [.battery(.init(level: 82, state: .discharging))]
        try phone.link(in: store)
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await eventually("reported") { device?.battery != nil }
        try connections.unlink("phone-1")
        bonjour.listed = [:]
        try phone.link(in: store)
        #expect(device != nil && device?.battery == nil)
    }

    /// An older phone app would end the session.
    @Test func aPhoneThatSaysNothingAboutTextsIsNotAskedForThem() async throws {
        let phone = try await connectedPhone()
        defer { phone.stop() }
        phone.answerTexts = { message in
            switch message {
            case .listConversations(let request): [.conversations(.init(id: request.id, page: .init(items: [], total: 0)))]
            case .sendText(let request): [.textResult(.init(request: request.request, conversation: "3"))]
            default: []
            }
        }
        #expect(connections.textsState(of: "phone-1") == nil)
        await #expect(throws: FileListError.offline) { try await connections.conversations(on: "phone-1", matching: nil, page: .init()) }
        await #expect(throws: TextSendError.offline) { try await connections.send("Hi", to: "123", from: "phone-1") }
        connections.markRead("3", upTo: "41", on: "phone-1")

        try await phone.session?.send(.textsChanged(.init(access: true)))
        try await eventually("it knows them") { connections.textsState(of: "phone-1")?.access == true }
        #expect(try await connections.conversations(on: "phone-1", matching: nil, page: .init()).items.isEmpty)
        #expect(try await connections.send("Hi", to: "123", from: "phone-1") == "3")
        connections.markRead("3", upTo: "42", on: "phone-1")
        try await eventually("told what was read") { phone.received.last == .markRead(.init(conversation: "3", text: "42")) }
        #expect(phone.received.count { if case .markRead = $0 { true } else { false } } == 1)

        let first = connections.textsState(of: "phone-1")
        try await phone.session?.send(.textsChanged(.init(access: true)))
        try await eventually("another change") { connections.textsState(of: "phone-1") != first }

        bonjour.listed = [:]
        phone.session?.close()
        try await eventually("gone") { connections.textsState(of: "phone-1") == nil }
    }

    /// An older phone app would end the session.
    @Test func onlyAPhoneThatKnowsCallsIsAskedForThem() async throws {
        let phone = try await connectedPhone()
        defer { phone.stop() }
        phone.answerCalls = { message in
            guard case .listCalls(let request) = message else { return [] }
            return [.calls(.init(id: request.id, page: .init(items: [], total: 0)))]
        }
        phone.answerTexts = { message in
            guard case .listContacts(let request) = message else { return [] }
            return [.contacts(.init(id: request.id, page: .init(items: [], total: 0)))]
        }
        let line = connections.line(of: "phone-1")
        #expect(line.access == nil)
        await #expect(throws: FileListError.offline) { try await connections.calls(on: "phone-1", matching: nil, missed: false, page: .init()) }
        await #expect(throws: FileListError.offline) { try await connections.contacts(on: "phone-1", matching: nil, page: .init()) }

        try await phone.session?.send(.callState(.init(access: true, calls: [.init(id: "c1", state: .ringing, actions: [.answer])])))
        try await eventually("it rings") { line.main?.isRinging == true }
        #expect(try await connections.calls(on: "phone-1", matching: nil, missed: false, page: .init()).items.isEmpty)
        #expect(try await connections.contacts(on: "phone-1", matching: nil, page: .init()).items.isEmpty, "also without texts")

        bonjour.listed = [:]
        phone.session?.close()
        try await eventually("nobody knows whether it goes on") { line.calls.isEmpty && line.access == nil }
        #expect(connections.line(of: "phone-1") === line)
        try connections.unlink("phone-1")
        #expect(connections.line(of: "phone-1") !== line)
    }

    @Test func aPhoneSendsWhatIsCopiedOnlyIfThisMacWantsIt() async throws {
        var isOn = true
        var copied: [ClipboardText] = []
        var ended = 0
        connections.wantsClipboard = { _ in isOn }
        connections.onCopy = { id, text in if id == "phone-1" { copied.append(text) } }
        connections.onDisconnect = { _ in ended += 1 }
        let phone = try await connectedPhone()
        defer { phone.stop() }
        #expect(connections.sharesClipboard("phone-1") == nil, "an older phone app says nothing")
        let text = ClipboardText(id: 1, text: "Hi")
        try await phone.session?.send(.clipboardState(.init(access: true)))
        try await phone.session?.send(.clipboardText(text))
        try await eventually("copied") { copied == [text] && connections.sharesClipboard("phone-1") == true }

        isOn = false
        connections.refresh("phone-1")
        #expect(connections.sharesClipboard("phone-1") == nil)
        let others = Subscribe.allTopics.filter { $0 != .clipboard }
        try await eventually("asked for everything else") { phone.received.last == .subscribe(.init(topics: others)) && others.count == Subscribe.allTopics.count - 1 }

        #expect(ended == 0)
        phone.session?.close()
        try await eventually("it left") { ended == 1 }
    }

    @Test func theInboxOfAPhoneStaysUntilItIsRemoved() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.reports = [
            .notificationSync(.init(access: true, ids: [PeerMessageTests.mailId])), .notificationPosted(PeerMessageTests.mail),
        ]
        try phone.link(in: store)
        bonjour.listed["phone-1"] = [phone.endpoint]
        let inbox = connections.inbox(of: "phone-1")
        try await eventually("there") { inbox.isConnected && inbox.notifications == [PeerMessageTests.mail] }
        phone.session?.close()
        try await eventually("gone") { !inbox.isConnected }
        try await eventually("back") { inbox.isConnected && phone.session != nil }
        #expect(connections.inbox(of: "phone-1") === inbox)

        try connections.unlink("phone-1")
        #expect(inbox.notifications.isEmpty && inbox.access == nil)
        #expect(connections.inbox(of: "phone-1") !== inbox)
    }

    @Test func onlyAConnectedPhoneIsAskedForFiles() async throws {
        await #expect(throws: FileListError.offline) { try await connections.files(on: "phone-1", in: "", page: .init()) }
        let phone = try await connectedPhone()
        defer { phone.stop() }
        let page = Page(items: [PeerMessageTests.photo], total: 1)
        phone.answerFiles = { [.files(.init(id: $0.id, page: page))] }
        #expect(try await connections.files(on: "phone-1", in: "DCIM", page: .init()) == page)
        await #expect(throws: FileListError.offline) { try await connections.files(on: "phone-2", in: "", page: .init()) }
    }

    // MARK: - Removing

    @Test func aPhoneThatRemovedThisMacIsLeftAloneUntilItIsLinkedAgain() async throws {
        let phone = try await connectedPhone()
        defer { phone.stop() }
        phone.isLinked = false
        try await phone.session?.send(.notLinked(.init()))
        try await eventually("removed") { status() == .removed }
        try await waitForRetries()
        #expect(phone.handshakes == 1)
        #expect(store.devices.count == 1, "it stays listed")

        bonjour.listed = [:]
        try await Task.sleep(for: .milliseconds(50))
        #expect(status() == .removed, "also when the phone left")
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await eventually("it is asked again") { phone.handshakes == 2 && status() == .removed }
        try await waitForRetries()
        #expect(phone.handshakes == 2)

        phone.isLinked = true
        try phone.link(in: store)
        connections.linked("phone-1") // `RootView` calls it after pairing.
        try await eventually("connected") { status() == .connected }
        phone.session?.close()
        try await eventually("it ended") { status() != .connected }
        #expect(status() == .offline)
    }

    /// Linked again, but gone before it could connect.
    @Test func linkingAgainForgetsTheRemoval() async throws {
        let phone = try await connectedPhone()
        try await phone.session?.send(.notLinked(.init()))
        try await eventually("removed") { status() == .removed }
        phone.stop()
        connections.linked("phone-1")
        try await eventually("offline") { status() == .offline }
    }

    @Test func removingAConnectedPhoneTellsIt() async throws {
        let phone = try await connectedPhone()
        defer { phone.stop() }
        try connections.unlink("phone-1")
        #expect(connections.devices.isEmpty)
        try await eventually("told") { phone.received.last == .notLinked(.init()) && phone.session == nil }
        try await waitForRetries()
        #expect(phone.handshakes == 1)
    }

    @Test func removingAPhoneWhileItConnectsTellsIt() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.isSlow = true
        try phone.link(in: store)
        bonjour.listed["phone-1"] = [phone.endpoint]
        try await eventually("connecting") { !phone.received.isEmpty }
        try connections.unlink("phone-1")
        phone.isSlow = false
        try await eventually("told") { phone.received.last == .notLinked(.init()) }
        #expect(store.devices.isEmpty)
        try await waitForRetries()
        #expect(phone.handshakes == 1)
    }

    @Test func removingAPhoneThatIsAway() async throws {
        let phone = try await FakePhone()
        try phone.link(in: store)
        try connections.unlink("phone-1")
        #expect(store.devices.isEmpty)
        #expect(throws: TrustedDeviceStoreError.deviceNotFound(deviceId: "phone-1")) { try connections.unlink("phone-1") }
        phone.stop()
    }

    /// Linked again after its key changed, which needs a removal first.
    @Test func aPhoneLinkedAgainWithAnotherKeyConnects() async throws {
        let old = try await connectedPhone()
        try connections.unlink("phone-1")
        old.stop()
        let new = try await linkedPhone()
        defer { new.stop() }
        connections.linked("phone-1")
        try await eventually("connected") { status() == .connected && new.session != nil }
    }

    // MARK: - Mirroring

    @Test func onlyAPhoneThatSaysSoIsAskedForItsScreen() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        final class Nobody: ScreenReceiver {
            nonisolated func start(_ video: MirrorVideo) throws(MirrorEnd) {}
            nonisolated func show(_ frame: Data) throws(MirrorEnd) -> Bool { true }
        }
        try await eventually("connected") { status() == .connected && phone.subscriptions == 1 }
        #expect(!connections.canMirror("phone-1"), "an older app")
        #expect(await connections.mirror("phone-1", to: Nobody()) == .offline)
        #expect(!phone.received.contains(.startMirror(.init(id: 1))), "it would end the session")

        try await phone.session?.send(.mirrorReady(.init()))
        try await eventually("ready") { connections.canMirror("phone-1") }
        phone.answerMirror = { _ in [PeerMessageTests.ended(.declined, id: 1)] }
        #expect(await connections.mirror("phone-1", to: Nobody()) == .declined)

        bonjour.listed["phone-1"] = []
        phone.session?.close()
        try await eventually("gone") { !connections.canMirror("phone-1") }
    }

    // MARK: - Control

    @Test func onlyAPhoneThatAllowsItIsControlledAndOnlyWhileItsScreenIsShown() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        final class Screen: ScreenReceiver {
            nonisolated func start(_ video: MirrorVideo) throws(MirrorEnd) {}
            nonisolated func show(_ frame: Data) throws(MirrorEnd) -> Bool { true }
        }
        func inputs() -> [PeerMessage.Content] {
            phone.received.filter {
                switch $0 {
                case .touchScreen, .pressKey, .typeText: true
                default: false
                }
            }
        }
        try await eventually("connected") { status() == .connected && phone.subscriptions == 1 }
        #expect(connections.allowsControl("phone-1") == nil, "an older app")
        try await phone.session?.send(.mirrorReady(.init()))
        try await phone.session?.send(PeerMessageTests.control(false))
        try await eventually("not allowed") { connections.allowsControl("phone-1") == false && connections.canMirror("phone-1") }

        phone.answerMirror = { message in
            guard message == .startMirror(.init(id: 1)) else { return [] }
            var video = PeerMessageTests.screen
            video.id = 1
            return [.mirrorVideo(video), PeerMessageTests.frame(1, Data("a".utf8), key: true, id: 1)]
        }
        let mirror = Task { await connections.mirror("phone-1", to: Screen()) }
        try await eventually("shown") { phone.received.contains(.mirrorFrameReceived(.init(id: 1, number: 1, needsKey: false))) }
        connections.control("phone-1", .key(.home))
        try await phone.session?.send(PeerMessageTests.control(true))
        try await eventually("allowed") { connections.allowsControl("phone-1") == true }
        let done: [ControlInput] = [
            .touch(.down, at: CGPoint(x: 5, y: 6), in: CGSize(width: 864, height: 1920), time: 1), .key(.volumeUp), .text("hi"),
        ]
        for input in done { connections.control("phone-1", input) }
        try await eventually("done in its order") { inputs() == done.flatMap { $0.messages(for: 1) } }

        mirror.cancel()
        _ = await mirror.value
        connections.control("phone-1", .key(.back))
        try await Task.sleep(for: .milliseconds(100))
        #expect(inputs().count == 3, "the screen isn't shown any more")

        bonjour.listed["phone-1"] = []
        phone.session?.close()
        try await eventually("gone") { connections.allowsControl("phone-1") == nil }
    }
}
