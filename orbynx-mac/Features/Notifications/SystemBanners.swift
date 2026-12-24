import UserNotifications

/// Banners in the Notification Center of macOS.
final class SystemBanners: NSObject, BannerSystem {
    var onAction: (_ bannerId: String, Banner.Action) async -> Void = { _, _ in }

    private let center = UNUserNotificationCenter.current()

    private nonisolated static let reply = "reply"
    private nonisolated static let clear = "clear"

    /// Make it while the app launches: macOS then hands over a click that opened the app.
    override init() {
        super.init()
        center.delegate = self
        let actions: [(canReply: Bool, canClear: Bool)] = [(true, true), (true, false), (false, true)]
        center.setNotificationCategories(Set(actions.map { canReply, canClear in
            var actions: [UNNotificationAction] = []
            if canReply {
                actions.append(UNTextInputNotificationAction(identifier: Self.reply, title: "Reply", textInputButtonTitle: "Send", textInputPlaceholder: "Reply"))
            }
            if canClear { actions.append(UNNotificationAction(identifier: Self.clear, title: "Clear")) }
            return UNNotificationCategory(identifier: Self.category(canReply, canClear), actions: actions, intentIdentifiers: [])
        }))
    }

    func askForPermission() async {
        // The user can change it in System Settings, so the answer is not kept.
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func show(_ banner: Banner) {
        let content = UNMutableNotificationContent()
        content.title = banner.title
        content.subtitle = banner.subtitle
        content.body = banner.body
        content.threadIdentifier = banner.thread
        content.categoryIdentifier = Self.category(banner.canReply, banner.canClear)
        content.sound = .default
        // It fails only without permission, and then the page has it.
        center.add(UNNotificationRequest(identifier: banner.id, content: content, trigger: nil)) { _ in }
    }

    func remove(_ ids: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func removeAll() async {
        center.removeAllDeliveredNotifications()
        // Answered after the removal, which itself says nothing.
        _ = await center.deliveredNotifications().count
    }

    private nonisolated static func category(_ canReply: Bool, _ canClear: Bool) -> String {
        [canReply ? reply : nil, canClear ? clear : nil].compactMap(\.self).joined(separator: "+")
    }
}

extension SystemBanners: UNUserNotificationCenterDelegate {
    /// Also while Orbynx is in front: the user may look at another page.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action: Banner.Action
        switch response.actionIdentifier {
        case UNNotificationDefaultActionIdentifier: action = .open
        case Self.clear: action = .clear
        case Self.reply:
            guard let response = response as? UNTextInputNotificationResponse else { return }
            action = .reply(response.userText)
        default: return
        }
        await onAction(response.notification.request.identifier, action)
    }
}
