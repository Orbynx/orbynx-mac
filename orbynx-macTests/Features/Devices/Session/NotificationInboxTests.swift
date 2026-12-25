import CoreGraphics
import Foundation
import ImageIO
import OrbynxNoise
import OrbynxProtocol
import Testing
import UniformTypeIdentifiers
@testable import orbynx_mac

/// The notifications of a simulated phone, over a real session.
@Suite("NotificationInbox", .timeLimit(.minutes(1)))
final class NotificationInboxTests {
    typealias Item = PhoneNotification
    private let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
    private let inbox = NotificationInbox(undoTime: .milliseconds(150))
    private var running: Task<Void, any Error>?

    isolated deinit { running?.cancel() }

    private static func id(_ number: Int) -> String { String(format: "%032x", number) }

    private func item(_ number: Int, _ text: String = "a", time: Int64? = nil, alerts: Bool = true, clearable: Bool = true, icon: String? = nil) -> Item {
        var hasher = 5381
        for byte in text.utf8 { hasher = hasher &* 33 &+ Int(byte) }
        return .init(
            id: Self.id(number), revision: String(format: "%016x", hasher), app: .init(id: "app", name: "App", icon: icon), title: "T", text: text,
            time: time ?? Int64(number), alerts: alerts, clearable: clearable,
            actions: [.init(id: 0, title: "Reply", kind: .reply), .init(id: 1, title: "Read", kind: .button)]
        )
    }

    private func sync(_ items: Item...) -> [PeerMessage.Content] {
        [.notificationSync(.init(access: true, ids: items.map(\.id)))] + items.map(PeerMessage.Content.notificationPosted)
    }

    /// A session as `DeviceConnections` holds it, with this phone's notifications.
    private func connect(_ phone: FakePhone, _ reports: [PeerMessage.Content]) async throws -> DeviceSession {
        phone.reports = reports
        let device = try store.device(id: phone.id) ?? phone.link(in: store)
        let channel = try await SecureChannel.initiate(
            on: TCPConnection(to: phone.endpoint), identity: .generate(config: defaultNoiseConfig()), remotePublicKey: phone.identity.publicKey()
        )
        let session = try await DeviceSession.open(on: channel, with: device, thisMac: DeviceSessionTests.mac)
        inbox.connected(session)
        running = Task { [inbox] in
            defer { inbox.disconnected(session) }
            try await session.run { report in
                switch report {
                case .notificationSync(let sync): inbox.sync(sync)
                case .notificationPosted(let notification): inbox.post(notification)
                case .notificationsRemoved(let ids): inbox.remove(ids)
                default: break
                }
            }
        }
        session.subscribe()
        return session
    }

    private var shown: [Int] { inbox.notifications.compactMap { Int($0.id, radix: 16) } }

    private func commands(_ phone: FakePhone) -> [PeerMessage.Content] {
        phone.received.filter { message in
            switch message {
            case .dismissNotifications, .pressNotification, .snoozeNotification: true
            default: false
            }
        }
    }

    /// Does what it is asked, like the real phone.
    private func obeys(_ phone: FakePhone, failure: NotificationResult.Failure? = nil) {
        phone.answerNotifications = { message in
            switch message {
            case .dismissNotifications(let command):
                [.notificationResult(.init(request: command.request, failure: failure))] + (failure == nil ? [.notificationsRemoved(.init(ids: command.ids))] : [])
            case .pressNotification(let command): [.notificationResult(.init(request: command.request, failure: failure))]
            case .snoozeNotification(let command):
                [.notificationResult(.init(request: command.request, failure: failure)), .notificationsRemoved(.init(ids: [command.id]))]
            default: []
            }
        }
    }

    // MARK: - The list

    @Test func theListFollowsThePhone() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        #expect(inbox.access == nil)
        _ = try await connect(phone, sync(item(1), item(3), item(2)))
        try await eventually("all of them, newest first") { shown == [3, 2, 1] }
        #expect(inbox.arrivals.isEmpty, "they were there before")

        try await phone.session?.send(.notificationPosted(item(4)))
        try await phone.session?.send(.notificationPosted(item(1, "b", time: 9)))
        try await phone.session?.send(.notificationPosted(item(2, "quiet", alerts: false)))
        try await phone.session?.send(.notificationsRemoved(.init(ids: [Self.id(3), "unknown"])))
        try await eventually("changed") { shown == [1, 4, 2] }
        #expect(inbox.arrivals == [Self.id(1), Self.id(4)])
        inbox.hasArrived(Self.id(4))
        #expect(inbox.arrivals == [Self.id(1)])
    }

    @Test func afterALostConnectionTheListStaysAndOnlyNewOnesArrive() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        _ = try await connect(phone, sync(item(1), item(2)))
        try await eventually("both") { shown == [2, 1] }
        phone.session?.close()
        try await eventually("offline") { !inbox.isConnected }
        #expect(shown == [2, 1])
        inbox.clear([Self.id(1)])
        #expect(inbox.activities[Self.id(1)] == .failed(.offline))
        #expect(shown == [2, 1])

        _ = try await connect(phone, sync(item(2), item(3)))
        try await eventually("the new list") { shown == [3, 2] }
        #expect(inbox.isConnected)
    }

    @Test func withoutAccessNothingIsLeft() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        _ = try await connect(phone, sync(item(1)))
        try await eventually("one") { shown == [1] }
        try await phone.session?.send(.notificationSync(.init(access: false, ids: [])))
        try await phone.session?.send(.notificationPosted(item(2)))
        try await phone.session?.send(.pong(.init()))
        try await eventually("none") { inbox.access == false && shown.isEmpty }
    }

    @Test func messagesOutsideTheContractEndTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        for bad in [PeerMessage.Content.notificationSync(.init(access: true, ids: ["a"])), .notificationPosted(item(1, String(repeating: "a", count: 4_001))),
                    .image(.init(id: "a", png: nil)), .dismissNotifications(.init(request: 1, ids: []))] {
            _ = try await connect(phone, [bad])
            await #expect(throws: SecureChannelError.unexpectedMessage) { try await running?.value }
        }
    }

    // MARK: - Clearing

    @Test func oneIsClearedAtOnce() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        obeys(phone)
        _ = try await connect(phone, sync(item(1), item(2), item(3, clearable: false)))
        try await eventually("all") { shown.count == 3 }
        inbox.clear([Self.id(1), Self.id(3), "unknown"])
        #expect(shown == [3, 2])
        #expect(inbox.undo == nil)
        try await eventually("asked") { commands(phone) == [.dismissNotifications(.init(request: 1, ids: [Self.id(1)]))] }
    }

    @Test func manyWaitForUndoAndOneThatChangesStays() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        obeys(phone)
        _ = try await connect(phone, sync(item(1), item(2), item(3)))
        try await eventually("all") { shown.count == 3 }

        inbox.clear((1...3).map(Self.id))
        #expect(shown.isEmpty)
        inbox.undoClear()
        #expect(shown == [3, 2, 1])
        try await Task.sleep(for: .milliseconds(300))
        #expect(commands(phone).isEmpty, "the phone never heard of it")

        inbox.clear((1...3).map(Self.id))
        try await phone.session?.send(.notificationPosted(item(2, "a new message")))
        try await phone.session?.send(.notificationPosted(item(4)))
        try await eventually("the user hasn't seen these") { shown == [4, 2] }
        try await eventually("asked") { commands(phone) == [.dismissNotifications(.init(request: 1, ids: [Self.id(1), Self.id(3)]))] }
        #expect(inbox.undo == nil)
    }

    @Test func aSecondClearAllSendsTheFirst() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        obeys(phone)
        _ = try await connect(phone, sync(item(1), item(2), item(3), item(4)))
        try await eventually("all") { shown.count == 4 }
        inbox.clear([Self.id(1), Self.id(2)])
        inbox.clear([Self.id(3), Self.id(4)])
        inbox.undoClear()
        #expect(shown == [4, 3])
        try await eventually("the first") { commands(phone).count == 1 }
        #expect(commands(phone) == [.dismissNotifications(.init(request: 1, ids: [Self.id(1), Self.id(2)]))])
    }

    @Test func whatThePhoneRefusesComesBackAndSaysWhy() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        obeys(phone, failure: .noAccess)
        _ = try await connect(phone, sync(item(1), item(2)))
        try await eventually("all") { shown.count == 2 }
        inbox.clear([Self.id(1)])
        try await eventually("back") { shown == [2, 1] && inbox.activities[Self.id(1)] == .failed(.noAccess) }
        try await phone.session?.send(.notificationPosted(item(1, "b")))
        try await eventually("a change takes the message away") { inbox.activities.isEmpty }
    }

    // MARK: - Replies and buttons

    @Test func aReplyThatFailsIsKept() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        _ = try await connect(phone, sync(item(1)))
        try await eventually("one") { shown == [1] }
        let chat = inbox.notifications[0]
        obeys(phone, failure: .changed)
        #expect(await !inbox.reply(" hi ", with: chat.actions[0], to: chat))
        #expect(inbox.drafts[chat.id] == "hi")
        #expect(inbox.activities[chat.id] == .failed(.changed))

        obeys(phone)
        #expect(await inbox.reply("hi", with: chat.actions[0], to: chat))
        #expect(inbox.drafts.isEmpty && inbox.activities.isEmpty)
        #expect(await !inbox.reply(" \n", with: chat.actions[0], to: chat))
        await inbox.press(chat.actions[1], of: chat)
        #expect(commands(phone) == [
            .pressNotification(.init(request: 1, id: chat.id, revision: chat.revision, action: 0, text: "hi")),
            .pressNotification(.init(request: 2, id: chat.id, revision: chat.revision, action: 0, text: "hi")),
            .pressNotification(.init(request: 3, id: chat.id, revision: chat.revision, action: 1, text: nil)),
        ])
    }

    @Test func aLostConnectionEndsACommand() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        _ = try await connect(phone, sync(item(1)))
        try await eventually("one") { shown == [1] }
        let chat = inbox.notifications[0]
        let press = Task { await inbox.press(chat.actions[1], of: chat) }
        try await eventually("asked") { commands(phone).count == 1 }
        #expect(inbox.activities[chat.id] == .pressing(action: 1))
        phone.session?.close()
        await press.value
        #expect(inbox.activities[chat.id] == .failed(.disconnected))
    }

    @Test func snoozingHidesItUntilItComesBack() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        obeys(phone)
        _ = try await connect(phone, sync(item(1)))
        try await eventually("one") { shown == [1] }
        await inbox.snooze(inbox.notifications[0], minutes: 15)
        #expect(commands(phone) == [.snoozeNotification(.init(request: 1, id: Self.id(1), minutes: 15))])
        #expect(shown.isEmpty)
        try await phone.session?.send(.notificationPosted(item(1)))
        try await eventually("back") { shown == [1] && inbox.arrivals == [Self.id(1)] }
    }

    /// The phone ends the session after 16 that it has not answered.
    @Test func neverMoreThanSixteenAreOpen() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await connect(phone, sync())
        try await eventually("synced") { inbox.access == true }
        let tasks = (0..<20).map { _ in Task { try? await session.perform(timeout: .milliseconds(100)) { .snoozeNotification(.init(request: $0, id: Self.id(1), minutes: 1)) } } }
        for task in tasks { await task.value }
        try await eventually("sixteen") { commands(phone).count == 16 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(commands(phone).count == 16, "also after nobody waits any more")
        try await phone.session?.send(.notificationResult(.init(request: 1)))
        try await eventually("the next one") { commands(phone).count == 17 }
    }

    // MARK: - Pictures

    private static func png(_ size: Int, red: CGFloat = 1) -> Data {
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(red: red, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    @Test func eachPictureIsLoadedOnceAndForgotten() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let icons = [Self.id(100), Self.id(101)]
        phone.answerNotifications = { message in
            guard case .loadImage(let request) = message else { return [] }
            return [.image(.init(id: request.id, png: request.id == icons[0] ? Self.png(64) : nil))]
        }
        _ = try await connect(phone, sync(item(1, icon: icons[0]), item(2, icon: icons[0]), item(3, icon: icons[1])))
        try await eventually("both") { inbox.pictures.count == 2 }
        #expect(inbox.pictures[icons[0]]??.tint?.red ?? 0 > 0.9)
        #expect((inbox.pictures[icons[1]] ?? nil) == nil, "asked, and there is none")
        #expect(phone.received.count { if case .loadImage = $0 { true } else { false } } == 2)
        try await phone.session?.send(.notificationsRemoved(.init(ids: [Self.id(1), Self.id(3)])))
        try await eventually("forgotten") { Array(inbox.pictures.keys) == [icons[0]] }
    }

    @Test func onlySmallPicturesAreDecoded() {
        #expect(NotificationPicture(png: Self.png(128)) != nil)
        #expect(NotificationPicture(png: Self.png(129)) == nil)
        #expect(NotificationPicture(png: Data("GIF89a".utf8)) == nil)
        #expect(NotificationPicture(png: Data()) == nil)
        #expect(NotificationPicture(png: Self.png(16, red: 0))?.tint == nil, "black has no color")
    }
}
