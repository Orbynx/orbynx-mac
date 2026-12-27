import Observation

/// What the window shows. It outlives the window, so that it opens where the
/// user left it, and a banner can choose the page before there is a window.
@Observable
final class Navigation {
    /// The device being shown. `nil`, or a device that is gone, shows the list.
    var deviceId: String?
    var page = DevicePage.dashboard
    /// Whether the Link New Device screen is open.
    var isLinking = false
    /// The window is in front of all others.
    var isInFront = false

    /// The device whose notifications the user is looking at.
    var watchedDeviceId: String? { isInFront && !isLinking && page == .notifications ? deviceId : nil }

    /// The device whose calls the user is looking at.
    var watchedCallsId: String? { isInFront && !isLinking && page == .calls ? deviceId : nil }

    func openCalls(of deviceId: String) {
        (self.deviceId, page, isLinking) = (deviceId, .calls, false)
    }

    func openNotifications(of deviceId: String) {
        (self.deviceId, page, isLinking) = (deviceId, .notifications, false)
    }

    func openMirroring(of deviceId: String) {
        (self.deviceId, page, isLinking) = (deviceId, .mirroring, false)
    }
}
