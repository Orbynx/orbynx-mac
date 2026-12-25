import Foundation
import OrbynxProtocol

/// Why a phone did not send a text.
nonisolated enum TextSendError: Error, Equatable, Sendable {
    /// The phone's user doesn't let Orbynx send texts.
    case noAccess
    /// The phone has no mobile network.
    case noService
    /// The phone or the mobile network refused it.
    case refused
    /// The phone is not connected, so it was never asked.
    case offline
    /// Nobody said whether it was sent. It may have been.
    case unconfirmed

    init(_ failure: SendTextResult.Failure) {
        self = switch failure {
        case .noAccess: .noAccess
        case .noService: .noService
        case .unconfirmed: .unconfirmed
        // A newer phone may know more failures.
        case .failed, .unspecified, .UNRECOGNIZED: .refused
        }
    }

    /// Whether it was certainly not sent, so that sending it again can't make two.
    var isCertain: Bool { self != .unconfirmed }
}

extension TextSendError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noAccess: "On the phone, open Orbynx, tap this Mac and choose Allow Messages."
        case .noService: "The phone has no mobile network."
        case .refused: "The phone or its mobile network didn't accept it."
        case .offline: "The phone is not connected."
        case .unconfirmed: "The phone didn't say whether it was sent. Check there before you send it again."
        }
    }
}
