import Foundation
import OrbynxProtocol

/// Why something could not be done with a phone's notification.
nonisolated enum NotificationActionError: Error, Equatable, Sendable {
    /// The phone's user doesn't let Orbynx read notifications any more.
    case noAccess
    /// There is no such notification any more.
    case gone
    /// It is not the one that the user saw.
    case changed
    /// The app wants the phone to be unlocked first.
    case locked
    /// The app on the phone didn't take it.
    case failed
    /// The phone is not connected, so it was never asked.
    case offline
    /// The session ended before the answer came. It may have worked.
    case disconnected
    case timedOut

    init(_ failure: NotificationResult.Failure) {
        self = switch failure {
        case .noAccess: .noAccess
        case .gone: .gone
        case .changed: .changed
        case .locked: .locked
        // A newer phone may know more failures.
        case .failed, .unspecified, .UNRECOGNIZED: .failed
        }
    }
}

extension NotificationActionError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noAccess: "Orbynx can't read notifications on the phone any more."
        case .gone: "This notification is no longer on the phone."
        case .changed: "It has changed on the phone. Look at it again first."
        case .locked: "Unlock the phone first. The app asks for that."
        case .failed: "The app on the phone didn't accept it."
        case .offline: "The phone is not connected."
        case .disconnected: "The connection ended. Check on the phone whether it worked."
        case .timedOut: "The phone didn't answer. Check there whether it worked."
        }
    }
}
