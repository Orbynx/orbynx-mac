import Foundation
import Observation
import OrbynxNoise
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// Banners for a simulated phone, over a real session and without a window.
/// Only macOS is replaced.
@Suite("BannerCenter", .timeLimit(.minutes(1)))
final class BannerCenterTests {
    private final class FakeSystem: BannerSystem {
        var onAction: (String, Banner.Action) async -> Void = { _, _ in }
        private(set) var asked = 0
        private(set) var cleanups = 0
        private(set) var banners: [Banner] = []

        func askForPermission() async { asked += 1 }
        func show(_ banner: Banner) { remove([banner.id]); banners.append(banner) }
        func remove(_ ids: [String]) { banners.removeAll { ids.contains($0.id) } }
        func removeAll() async { (banners, cleanups) = ([], cleanups + 1) }
    }

    @Observable fileprivate final class Page { var deviceId: String? }

    private let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
    private let system = FakeSystem()
    private let page = Page()
    private var opened: [String] = []
    private var phone: FakePhone!
    private var connections: DeviceConnections!
    private var center: BannerCenter!
    private var running: [Task<Void, Never>] = []

    isolated deinit {
        running.forEach { $0.cancel() }
        phone?.stop()
    }

    private static func id(_ number: Int) -> String { String(format: "%032x", number) }
    private func bannerId(_ number: Int) -> String { "phone-1/\(Self.id(number))" }

    private func item(
        _ number: Int, _ text: String = "Hello", revision: Int = 0, title: String = "Maya", messages: [PhoneNotification.Message] = [],
        alerts: Bool = true, clearable: Bool = true, canReply: Bool = true
    ) -> PhoneNotification {
        .init(
            id: Self.id(number), revision: String(format: "%016x", revision), app: .init(id: "chat", name: "Chat"), title: title, text: text,
            messages: messages, time: Int64(number), alerts: alerts, clearable: clearable,
            actions: canReply ? [.init(id: 0, title: "Reply", kind: .reply)] : [.init(id: 0, title: "Read", kind: .button)]
        )
    }

    private func sync(_ items: [PhoneNotification]) -> [PeerMessage.Content] {
        [.notificationSync(.init(access: true, ids: items.map(\.id)))] + items.map(PeerMessage.Content.notificationPosted)
    }

    private func connect(_ items: PhoneNotification...) async throws {
        phone = try await FakePhone()
        phone.reports = sync(items)
        phone.answerNotifications = { message in
            switch message {
            case .pressNotification(let command): [.notificationResult(.init(request: command.request))]
            case .dismissNotifications(let command): [.notificationResult(.init(request: command.request)), .notificationsRemoved(.init(ids: command.ids))]
            default: []
            }
        }
        try phone.link(in: store)
        let identity = try OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
        connections = DeviceConnections(
            store: store, thisMac: DeviceSessionTests.mac, retryDelay: .milliseconds(20), endpoints: { [phone] _ in [phone!.endpoint] }
        ) { key, endpoint in
            try await .initiate(on: TCPConnection(to: endpoint), identity: identity, remotePublicKey: key)
        }
        center = BannerCenter(system: system, connections: connections, watchedDeviceId: { [page] in page.deviceId }) { [weak self] in self?.opened.append($0) }
        running = [Task { [center] in await center!.run() }, Task { [connections] in await connections!.run() }]
        try await eventually("the first list is here") { system.asked == 1 && system.cleanups == 1 }
        #expect(system.banners.isEmpty, "all of that was there before")
    }

    private var inbox: NotificationInbox { connections.inbox(of: "phone-1") }

    private func post(_ items: PhoneNotification...) async throws {
        for item in items { try await phone.session?.send(.notificationPosted(item)) }
    }

    @Test func eachNewOneGetsABannerUntilItIsGone() async throws {
        try await connect(item(1))
        try await post(
            item(2, "Quiet", alerts: false),
            item(3, "", title: "Group", messages: [.init(sender: "Tom", text: "At 7?", time: 0, mine: false)]),
            item(4, "Mine", messages: [.init(sender: nil, text: "Yes", time: 0, mine: true)]),
            item(5, "Update", title: "", clearable: false, canReply: false),
            item(1, "Changed", revision: 1)
        )
        try await eventually("three") { system.banners.count == 3 }
        #expect(system.banners == [
            .init(id: bannerId(3), title: "Group", subtitle: "Chat", body: "Tom: At 7?", thread: "phone-1/chat", canReply: true, canClear: true),
            .init(id: bannerId(5), title: "Chat", subtitle: "", body: "Update", thread: "phone-1/chat"),
            .init(id: bannerId(1), title: "Maya", subtitle: "Chat", body: "Changed", thread: "phone-1/chat", canReply: true, canClear: true),
        ])
        // Cleared on the phone, and on the page.
        try await phone.session?.send(.notificationsRemoved(.init(ids: [Self.id(3)])))
        try await eventually("one is gone") { system.banners.map(\.id) == [bannerId(5), bannerId(1)] }
        inbox.clear([Self.id(1)])
        #expect(system.banners.map(\.id) == [bannerId(5)])
        // Asking again brings the same list.
        connections.refresh("phone-1")
        phone.reports = sync([item(5, "Update", title: "", clearable: false, canReply: false)])
        try await eventually("asked again") { phone.subscriptions == 2 && inbox.notifications.count == 1 }
        #expect(system.banners.map(\.id) == [bannerId(5)])
        try connections.unlink("phone-1")
        #expect(system.banners.isEmpty)
    }

    @Test func whatCameWhileThePhoneWasAwayIsNewsOnce() async throws {
        try await connect(item(1), item(2))
        phone.reports = sync([item(4), item(3), item(2, "Changed", revision: 1), item(1)])
        phone.session?.close()
        try await eventually("three that differ") { system.banners.count == 3 }
        #expect(system.banners.map(\.id) == [2, 3, 4].map(bannerId), "the newest last, so that it is on top")

        phone.reports = sync((3...9).map { item($0, revision: 2) })
        phone.session?.close()
        try await eventually("one for all") { system.banners.contains { $0.id == "phone-1/missed" } }
        #expect(system.banners.last == .init(id: "phone-1/missed", title: "7 new notifications", body: "On Pixel 9", thread: "phone-1"))

        phone.reports = sync([])
        phone.session?.close()
        try await eventually("nothing left") { system.banners.isEmpty }
    }

    @Test func turningTheAccessOnIsNotNews() async throws {
        try await connect(item(1))
        try await phone.session?.send(.notificationSync(.init(access: false, ids: [])))
        for message in sync([item(1), item(2)]) { try await phone.session?.send(message) }
        try await eventually("both are here") { inbox.notifications.count == 2 && system.asked == 2 }
        #expect(system.banners.isEmpty)
    }

    @Test func noneForThePageInFront() async throws {
        try await connect()
        try await post(item(1))
        try await eventually("a banner") { system.banners.count == 1 }
        page.deviceId = "phone-1"
        try await eventually("seen") { system.banners.isEmpty }
        try await post(item(2))
        try await eventually("on the page") { inbox.notifications.count == 2 }
        #expect(system.banners.isEmpty)
        page.deviceId = "phone-2"
        try await post(item(3))
        try await eventually("another page") { system.banners.count == 1 }
    }

    @Test func aBannerCanReplyClearAndOpen() async throws {
        try await connect()
        try await post(item(1), item(2))
        try await eventually("both") { system.banners.count == 2 }
        // It has changed since, but it is the same conversation: the phone decides.
        try await post(item(1, "Quiet change", revision: 7, alerts: false))
        try await eventually("changed") { inbox.notifications.contains { $0.text == "Quiet change" } }

        await system.onAction(bannerId(1), .reply(" On my way "))
        #expect(phone.received.contains(.pressNotification(.init(request: 1, id: Self.id(1), revision: String(format: "%016x", 7), action: 0, text: "On my way"))))
        await system.onAction(bannerId(2), .clear)
        try await eventually("cleared at once") { phone.received.contains(.dismissNotifications(.init(request: 2, ids: [Self.id(2)]))) }
        #expect(opened.isEmpty)
        await system.onAction(bannerId(1), .open)
        await system.onAction("phone-1/missed", .open)
        await system.onAction("phone-9/x", .open)
        await system.onAction("nonsense", .clear)
        #expect(opened == ["phone-1", "phone-1"])
    }

    @Test func aReplyThatFailsSaysSo() async throws {
        try await connect()
        phone.answerNotifications = { message in
            guard case .pressNotification(let command) = message else { return [] }
            return [.notificationResult(.init(request: command.request, failure: .locked))]
        }
        try await post(item(1))
        try await eventually("a banner") { system.banners.count == 1 }
        await system.onAction(bannerId(1), .reply("Hi"))
        #expect(system.banners == [.init(
            id: bannerId(1), title: "Your reply to Maya was not sent", body: NotificationActionError.locked.localizedDescription, thread: "phone-1"
        )])
        #expect(inbox.drafts[Self.id(1)] == "Hi", "the page still has the text")
        await system.onAction("phone-1/\(Self.id(8))", .reply("Hi"))
        #expect(system.banners.last?.body == NotificationActionError.gone.localizedDescription)
    }

    @Test func aClickOnReceivedFilesShowsThem() async throws {
        try await connect()
        var shown = 0
        center.expectFiles()
        center.filesEnded("Received a.jpg", "From Pixel 9", from: "phone-1") { shown += 1 }
        center.filesEnded("Received b.jpg", "From Pixel 9", from: "phone-1") { shown += 10 }
        #expect(system.banners.map(\.title) == ["Received a.jpg", "Received b.jpg"])
        await system.onAction(system.banners[0].id, .open)
        #expect(shown == 1 && opened.isEmpty)
        center.removeFiles(of: "phone-2")
        #expect(system.banners.count == 2)
        center.removeFiles(of: "phone-1")
        #expect(!system.banners.contains { $0.title == "Received b.jpg" })
        try await eventually("asked for permission") { system.asked > 0 }
    }
}
