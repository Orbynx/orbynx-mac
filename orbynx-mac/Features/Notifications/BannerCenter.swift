import Foundation
import OrbynxProtocol

/// One macOS notification. macOS keeps its text until it is removed.
nonisolated struct Banner: Equatable, Identifiable, Sendable {
    enum Action: Equatable, Sendable {
        /// It was clicked.
        case open
        case clear
        case reply(String)
    }

    let id: String
    let title: String
    var subtitle = ""
    let body: String
    /// macOS stacks those with the same one.
    let thread: String
    var canReply = false
    var canClear = false
}

/// What shows the banners: macOS, or a test.
protocol BannerSystem: AnyObject {
    /// What the user did with a banner. The app may be put to sleep once it returns.
    var onAction: (_ bannerId: String, Banner.Action) async -> Void { get set }
    /// macOS asks the user once. Without permission, banners are ignored.
    func askForPermission() async
    /// Replaces the one with the same id.
    func show(_ banner: Banner)
    func remove(_ ids: [String])
    /// Returns when they are gone.
    func removeAll() async
}

/// Shows what arrives on the phones as macOS banners, and does what the user
/// chooses there. It works without a window.
///
/// macOS keeps the text of its banners. So this removes each one with its
/// notification, and all of them when Orbynx starts and quits.
final class BannerCenter {
    private let system: any BannerSystem
    private let connections: DeviceConnections
    private let watchedDeviceId: () -> String?
    private let onOpen: (_ deviceId: String) -> Void
    /// The ids of the banners that may still be there.
    private var shown: Set<String> = []

    /// What a click on the banner of received files does, by its id.
    private var fileBanners: [String: () -> Void] = [:]

    /// More that came while a phone was away become one banner.
    private static let maxAtOnce = 3

    /// - Parameters:
    ///   - watchedDeviceId: the device whose notifications the user is looking at. Observed by `run`.
    ///   - onOpen: shows the notifications of a device in the window.
    init(
        system: any BannerSystem, connections: DeviceConnections,
        watchedDeviceId: @escaping () -> String?, onOpen: @escaping (_ deviceId: String) -> Void
    ) {
        (self.system, self.connections) = (system, connections)
        (self.watchedDeviceId, self.onOpen) = (watchedDeviceId, onOpen)
        connections.onNews = { [weak self] in self?.handle($1, from: $0) }
        system.onAction = { [weak self] in await self?.perform($1, on: $0) }
    }

    /// Removes what an earlier run left behind, and then the banners of each
    /// device whose notifications the user looks at.
    func run() async {
        await system.removeAll()
        for await deviceId in Observations({ [watchedDeviceId] in watchedDeviceId() }) {
            guard let deviceId else { continue }
            remove(shown.filter { $0.hasPrefix(deviceId + "/") })
        }
    }

    func removeAll() async {
        shown = []
        fileBanners = [:]
        await system.removeAll()
    }

    // MARK: - Files

    /// macOS asks the user once, so before the first banner.
    func expectFiles() { Task { await system.askForPermission() } }

    /// Files from a phone arrived, or didn't.
    func filesEnded(_ title: String, _ text: String, from deviceId: String, onOpen: @escaping () -> Void) {
        let id = Self.filesPrefix(deviceId) + UUID().uuidString
        fileBanners[id] = onOpen
        show(Banner(id: id, title: title, body: text, thread: Self.filesPrefix(deviceId)))
    }

    /// The device was removed.
    func removeFiles(of deviceId: String) {
        remove(shown.filter { $0.hasPrefix(Self.filesPrefix(deviceId)) })
    }

    // MARK: - From the phones

    private func handle(_ news: NotificationInbox.News, from deviceId: String) {
        switch news {
        case .opened:
            Task { await system.askForPermission() }
        case .arrived(let notifications):
            guard let device = device(deviceId), watchedDeviceId() != deviceId else { return }
            if notifications.count > Self.maxAtOnce {
                show(Banner(
                    id: Self.summaryId(deviceId), title: "\(notifications.count) new notifications", body: "On \(device.name)", thread: deviceId
                ))
            } else {
                for notification in notifications.reversed() { show(banner(for: notification, on: device)) }
            }
        case .gone(let ids):
            remove(ids.map { Self.bannerId(deviceId, $0) })
            if inbox(deviceId)?.notifications.isEmpty ?? true { remove([Self.summaryId(deviceId)]) }
        }
    }

    private func banner(for notification: PhoneNotification, on device: LinkedDevice) -> Banner {
        var text = notification.text
        if let message = notification.messages.last {
            // In a group, the title is the group's name.
            let sender = message.senderOrNil.flatMap { $0 == notification.title ? nil : $0 }
            text = sender.map { "\($0): \(message.text)" } ?? message.text
        }
        let source = connections.devices.count > 1 ? "\(notification.app.name) on \(device.name)" : notification.app.name
        return Banner(
            id: Self.bannerId(device.id, notification.id),
            title: notification.title.isEmpty ? source : notification.title,
            subtitle: notification.title.isEmpty ? "" : source,
            body: text,
            thread: "\(device.id)/\(notification.app.id)",
            canReply: notification.actions.contains { $0.kind == .reply },
            canClear: notification.clearable
        )
    }

    // MARK: - From the user

    private func perform(_ action: Banner.Action, on bannerId: String) async {
        shown.remove(bannerId)
        if let open = fileBanners.removeValue(forKey: bannerId) {
            if action == .open { open() }
            return
        }
        // A device id has no slash.
        let parts = bannerId.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let device = device(parts[0]), let inbox = inbox(device.id) else { return }
        let id = parts[1]
        switch action {
        case .open: onOpen(device.id)
        case .clear: inbox.clear([id])
        case .reply(let text): await reply(text, to: id, in: inbox, on: device)
        }
    }

    /// The banner is gone, so if the reply fails, a new one says so.
    private func reply(_ text: String, to id: String, in inbox: NotificationInbox, on device: LinkedDevice) async {
        var failure = inbox.isConnected ? NotificationActionError.gone : .offline
        var name = device.name
        if let notification = inbox.notifications.first(where: { $0.id == id }) {
            guard let action = notification.actions.first(where: { $0.kind == .reply }) else { return }
            if await inbox.reply(text, with: action, to: notification) { return }
            if !notification.title.isEmpty { name = notification.title }
            if case .failed(let error) = inbox.activities[id] { failure = error }
        }
        show(Banner(id: Self.bannerId(device.id, id), title: "Your reply to \(name) was not sent", body: failure.localizedDescription, thread: device.id))
    }

    // MARK: - Private

    private func show(_ banner: Banner) {
        shown.insert(banner.id)
        system.show(banner)
    }

    private func remove(_ ids: some Collection<String>) {
        let ids = shown.intersection(ids)
        guard !ids.isEmpty else { return }
        shown.subtract(ids)
        for id in ids { fileBanners[id] = nil }
        system.remove(ids.sorted())
    }

    private func device(_ id: String) -> LinkedDevice? { connections.devices.first { $0.id == id } }

    /// `nil` if the device was removed. Asking for its inbox would make a new one.
    private func inbox(_ deviceId: String) -> NotificationInbox? { device(deviceId).map { connections.inbox(of: $0.id) } }

    private static func bannerId(_ deviceId: String, _ id: String) -> String { "\(deviceId)/\(id)" }
    /// No device id has an @.
    private static func filesPrefix(_ deviceId: String) -> String { "@files/\(deviceId)/" }
    private static func summaryId(_ deviceId: String) -> String { "\(deviceId)/missed" }
}
