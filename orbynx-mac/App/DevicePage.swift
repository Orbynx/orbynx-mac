/// The pages of one device, in the order of the sidebar.
nonisolated enum DevicePage: String, CaseIterable, Identifiable, Sendable {
    case dashboard, files, clipboard, mirroring, notifications, photos, messages, calls

    var id: Self { self }

    /// The others are planned: neither app has them yet, and their page says so.
    var isAvailable: Bool { [.dashboard, .files, .mirroring, .notifications, .photos, .messages].contains(self) }

    var title: String {
        switch self {
        case .dashboard: "Dashboard"
        case .files: "Files"
        case .clipboard: "Clipboard"
        case .mirroring: "Mirroring"
        case .notifications: "Notifications"
        case .photos: "Photos"
        case .messages: "Messages"
        case .calls: "Calls"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .files: "folder"
        case .clipboard: "clipboard"
        case .mirroring: "rectangle.on.rectangle"
        case .notifications: "bell"
        case .photos: "photo"
        case .messages: "message"
        case .calls: "phone"
        }
    }

    /// What the page is for.
    var summary: String {
        switch self {
        case .dashboard: "Battery, details and screen time."
        case .files: "Browse the files on your phone."
        case .clipboard: "Copy on one device and paste on the other."
        case .mirroring: "See your phone's screen on this Mac."
        case .notifications: "See your phone's notifications on this Mac, answer and clear them."
        case .photos: "Look through your phone's photos, and save them on this Mac."
        case .messages: "Read and send your phone's messages from this Mac."
        case .calls: "See who is calling your phone, and answer or decline."
        }
    }
}
