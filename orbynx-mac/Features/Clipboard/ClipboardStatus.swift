/// Whether a phone's clipboard is synchronized, and if not, why.
enum ClipboardStatus: Equatable {
    case on, off, offline, noAccess
    /// It is connected, and has not said yet whether it shares its clipboard.
    case waiting
    /// It said nothing for a while: its app doesn't know the clipboard.
    case outdated

    /// - Parameter access: what the phone said, or `nil`.
    init(isOn: Bool, isConnected: Bool, access: Bool?, isOutdated: Bool) {
        self = switch (isOn, isConnected, access) {
        case (false, _, _): .off
        case (_, false, _): .offline
        case (_, _, true?): .on
        case (_, _, false?): .noAccess
        case (_, _, nil): isOutdated ? .outdated : .waiting
        }
    }

    var title: String {
        switch self {
        case .on: "Clipboard sync is on"
        case .off: "Clipboard sync is off"
        case .offline: "Waiting for your phone"
        case .noAccess: "Your phone doesn't share its clipboard yet"
        case .waiting: "Asking your phone…"
        case .outdated: "Update Orbynx on your phone"
        }
    }

    func detail(deviceName: String) -> String {
        switch self {
        case .on: "Copy text on \(deviceName), then press ⌘V on this Mac."
        case .off: "What you copy on \(deviceName) stays there."
        case .offline: "\(deviceName) isn't connected. Sync goes on by itself once it is back."
        case .noAccess: "On the phone, open Orbynx, tap this Mac and choose Allow Clipboard. Sync starts right away."
        case .waiting: "This takes only a moment."
        case .outdated: "The app on \(deviceName) doesn't know the clipboard yet."
        }
    }

    var symbol: String {
        switch self {
        case .on: "checkmark"
        case .off: "pause"
        case .offline: "wifi.slash"
        case .noAccess: "lock"
        case .waiting: "ellipsis"
        case .outdated: "arrow.down.app"
        }
    }
}
