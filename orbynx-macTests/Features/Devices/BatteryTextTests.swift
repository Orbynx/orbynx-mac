import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("BatteryText")
struct BatteryTextTests {
    @Test func batteryText() {
        #expect(BatteryStatus(level: 82, state: .charging, source: .usb).detail == "Charging · USB")
        #expect(BatteryStatus(level: 80, state: .notCharging, source: .wireless).detail == "Not charging · Wireless")
        #expect(BatteryStatus(level: 20, state: .discharging).detail == "Low battery")
        #expect(BatteryStatus(level: 21, state: .discharging).detail == "On battery")
    }
}
