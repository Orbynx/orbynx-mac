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
    /// Whether the settings are open. The device behind them stays the same.
    var showsSettings = false
    /// Whether the gallery of themes is open, over the window.
    var showsThemes = false
    /// The window is in front of all others.
    var isInFront = false

    /// The device whose notifications the user is looking at.
    var watchedDeviceId: String? { isInFront && !isLinking && !showsSettings && page == .notifications ? deviceId : nil }

    /// The device whose calls the user is looking at.
    var watchedCallsId: String? { isInFront && !isLinking && !showsSettings && page == .calls ? deviceId : nil }

    func openCalls(of deviceId: String) { open(.calls, of: deviceId) }

    func openNotifications(of deviceId: String) { open(.notifications, of: deviceId) }

    func openMirroring(of deviceId: String) { open(.mirroring, of: deviceId) }

    /// Ends linking a device, as every other page does.
    func openSettings() { (showsSettings, isLinking) = (true, false) }

    private func open(_ page: DevicePage, of deviceId: String) {
        (self.deviceId, self.page, isLinking, showsSettings) = (deviceId, page, false, false)
    }
}
