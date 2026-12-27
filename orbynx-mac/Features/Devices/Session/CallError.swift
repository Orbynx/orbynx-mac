import Foundation
import OrbynxProtocol

/// Why a phone did not do something with a call.
nonisolated enum CallError: Error, Equatable, Sendable {
    /// The phone's user doesn't let Orbynx do it.
    case noAccess
    /// The call is over, or the headset is gone.
    case gone
    case failed
    /// The phone is not connected, so it was never asked.
    case offline
    /// The session ended before the answer came. It may have worked.
    case disconnected
    case timedOut

    init(_ failure: CallResult.Failure) {
        self = switch failure {
        case .noAccess: .noAccess
        case .gone: .gone
        // A newer phone may know more failures.
        case .failed, .unspecified, .UNRECOGNIZED: .failed
        }
    }
}

extension CallError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noAccess: "The phone doesn't allow it. Open Orbynx there, tap this Mac and look at Calls."
        case .gone: "That's no longer there."
        case .failed: "The phone didn't accept it."
        case .offline: "The phone is not connected."
        case .disconnected: "The connection ended. Look at the phone."
        case .timedOut: "The phone didn't answer. Look at the phone."
        }
    }
}
