import Foundation
import Testing
@testable import orbynx_mac

@Suite("PairingState")
struct PairingStateTests {
    @Test func happyPathTransitionsAreAllowed() {
        let path: [PairingState] = [.waitingForDevice, .exchangingKeys, .verifying, .approved, .paired]
        for (from, to) in zip(path, path.dropFirst()) {
            TestLog.log("\(from) → \(to): \(from.canTransition(to: to))")
            #expect(from.canTransition(to: to))
        }
    }

    @Test func everyIncompleteStateCanExpireOrFail() {
        for state in PairingState.allCases where !state.isCompleted {
            #expect(state.canTransition(to: .expired))
            #expect(state.canTransition(to: .failed))
        }
    }

    @Test func completedStatesAllowNoTransitions() {
        let completed = PairingState.allCases.filter(\.isCompleted)
        TestLog.log("completed states = \(completed)")
        #expect(Set(completed) == [.paired, .expired, .failed])
        for from in completed {
            for to in PairingState.allCases {
                #expect(!from.canTransition(to: to), "\(from) → \(to) must be rejected")
            }
        }
    }

    @Test func skippingStepsIsRejected() {
        #expect(!PairingState.waitingForDevice.canTransition(to: .verifying))
        #expect(!PairingState.waitingForDevice.canTransition(to: .paired))
        #expect(!PairingState.exchangingKeys.canTransition(to: .paired))
        #expect(!PairingState.verifying.canTransition(to: .paired))
        #expect(!PairingState.approved.canTransition(to: .verifying))
        #expect(!PairingState.verifying.canTransition(to: .waitingForDevice))
        #expect(!PairingState.waitingForDevice.canTransition(to: .waitingForDevice))
    }
}
