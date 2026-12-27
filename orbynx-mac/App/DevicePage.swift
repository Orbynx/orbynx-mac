/// The pages of one device, in the order of the sidebar.
nonisolated enum DevicePage: String, CaseIterable, Identifiable, Sendable {
    case dashboard, files, clipboard, mirroring, notifications, photos, messages, calls

    var id: Self { self }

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
}
