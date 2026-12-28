import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// Reads the Mac that runs the tests.
@Suite("MacStatus")
struct MacStatusTests {
    @Test func readsThisMac() async throws {
        let status = MacStatus()
        #expect(!status.read().hasProcessorLoad, "nothing to compare with yet")
        try await Task.sleep(for: .milliseconds(1200))
        let state = status.read()
        #expect(state.hasProcessorLoad && (0...100).contains(state.processorLoad))
        #expect(state.storageSize > 0 && (0...state.storageSize).contains(state.storageFree))
        #expect(state.memorySize == Int64(ProcessInfo.processInfo.physicalMemory) && (1...state.memorySize).contains(state.memoryUsed))
        #expect(state.uptime > 0 && !state.processor.isEmpty)
        #expect(state.processor.count <= ComputerState.maxTextLength && state.product.count <= ComputerState.maxTextLength)
        #expect(!state.hasBattery || state.battery.isValid)
    }

    @Test func aBatteryThatIsHeldIsNotCharging() {
        let battery = MacStatus.battery
        #expect(battery(80, true, false, false) == .init(level: 80, state: .notCharging, source: .ac))
        #expect(battery(100, true, false, true) == .init(level: 100, state: .full, source: .ac))
        #expect(battery(40, true, true, false) == .init(level: 40, state: .charging, source: .ac))
        #expect(battery(40, false, false, false) == .init(level: 40, state: .discharging))
    }
}
