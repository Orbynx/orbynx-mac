import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// What a phone says about its calls is checked before anything shows it.
@Suite("Call messages")
struct CallMessagesTests {
    private static let long = String(repeating: "a", count: 101)

    @Test func checksCalls() {
        func isValid(_ change: (inout PhoneCall) -> Void) -> Bool {
            var call = PhoneCall(id: "c1", number: "+15550100", name: "Maya", state: .active, seconds: 5)
            change(&call)
            return CallState(access: true, calls: [call]).isValid
        }
        #expect(isValid { _ in })
        #expect(isValid { ($0.id, $0.name) = (String(repeating: "a", count: 64), String(repeating: "é", count: 100)) })
        #expect(isValid { $0.clearNumber() } && isValid { $0.state = .UNRECOGNIZED(9) }, "a newer phone")
        #expect(!isValid { $0.id = "" } && !isValid { $0.id = String(repeating: "é", count: 33) })
        #expect(!isValid { $0.name = "" } && !isValid { $0.name = Self.long } && !isValid { $0.number = Self.long } && !isValid { $0.seconds = -1 })

        let calls = (1...9).map { PhoneCall(id: "\($0)", state: .holding) }
        #expect(CallState(access: true, calls: Array(calls.prefix(8))).isValid && !CallState(access: true, calls: calls).isValid)
        #expect(!CallState(access: true, calls: [calls[0], calls[0]]).isValid)
    }

    @Test func checksAudio() {
        let devices = (1...17).map { CallAudio.Device(id: "\($0)", name: "Buds", kind: .bluetooth) }
        func isValid(_ devices: [CallAudio.Device]) -> Bool { CallState(access: true, audio: .init(muted: false, devices: devices)).isValid }
        #expect(isValid([]) && isValid(Array(devices.prefix(16))) && !isValid(devices) && !isValid([devices[0], devices[0]]))
        #expect(!isValid([.init(id: "", name: "Buds", kind: .speaker)]) && !isValid([.init(id: "1", name: "", kind: .speaker)]))
    }

    @Test func checksTheHistory() {
        func isValid(_ time: Int64 = 0, seconds: Int32 = 0, number: String? = nil) -> Bool {
            CallList(id: 1, page: .init(items: [.init(id: "1", number: number, kind: .declined, time: time, seconds: seconds)], total: 1)).isValid
        }
        #expect(isValid() && isValid(253_402_300_799, seconds: .max, number: "1"))
        #expect(!isValid(-1) && !isValid(253_402_300_800) && !isValid(seconds: -1) && !isValid(number: "") && !isValid(number: Self.long))
    }
}
