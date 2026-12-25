import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("BatteryStatus")
struct BatteryStatusTests {
    @Test func batteryLevels() {
        #expect([-1, 0, 100, 101].map { BatteryStatus(level: $0, state: .full).isValid } == [false, true, true, false])
    }
}
