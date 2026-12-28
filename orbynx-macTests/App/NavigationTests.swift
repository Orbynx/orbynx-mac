import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("Navigation")
struct NavigationTests {
    @Test func notificationsAreWatchedOnlyInFront() {
        let navigation = Navigation()
        navigation.isLinking = true
        navigation.openNotifications(of: "phone")
        #expect(navigation.watchedDeviceId == nil, "the window is not in front")
        navigation.isInFront = true
        #expect(navigation.watchedDeviceId == "phone")
        navigation.isLinking = true
        #expect(navigation.watchedDeviceId == nil)
        navigation.isLinking = false
        navigation.page = .files
        #expect(navigation.watchedDeviceId == nil)
    }

    @Test func callsAreWatchedOnlyInFront() {
        let navigation = Navigation()
        navigation.openCalls(of: "phone")
        #expect(navigation.watchedCallsId == nil)
        navigation.isInFront = true
        #expect(navigation.watchedCallsId == "phone" && navigation.watchedDeviceId == nil)
        navigation.isLinking = true
        #expect(navigation.watchedCallsId == nil)
    }

    @Test func theSettingsAreOnTopOfAPage() {
        let navigation = Navigation()
        navigation.isInFront = true
        navigation.openNotifications(of: "phone")
        navigation.isLinking = true
        navigation.openSettings()
        #expect(navigation.showsSettings && !navigation.isLinking)
        #expect(navigation.watchedDeviceId == nil && navigation.watchedCallsId == nil)
        #expect(navigation.deviceId == "phone", "the user can go back to it")
        navigation.openCalls(of: "phone")
        #expect(!navigation.showsSettings && navigation.watchedCallsId == "phone")
    }

    @Test func theMenuSaysWhatADeviceDoes() {
        var device = LinkedDevice(id: "p", name: "Pixel", model: "", platform: "", kind: .phone, fingerprint: "", pairedAt: .now, lastConnectedAt: nil)
        device.battery = .init(level: 82, state: .discharging)
        #expect(MenuBarView.summary(of: device, notifications: 1) == "Offline, 1 notification")
        device.status = .connected
        #expect(MenuBarView.summary(of: device, notifications: 12) == "Connected, 82%, 12 notifications")
        #expect(MenuBarView.summary(of: device, notifications: 0) == "Connected, 82%")
    }
}
