import Foundation
import OrbynxProtocol

/// Why a phone doesn't show its screen on this Mac, or no longer.
nonisolated enum MirrorEnd: Error, Equatable, Sendable {
    /// The phone's user said no.
    case declined
    /// The phone's user didn't answer.
    case noAnswer
    /// Orbynx is closed on the phone and may not show notifications there.
    case cannotAsk
    /// The phone shows its screen on another Mac.
    case busy
    /// The phone's user ended it, or locked the phone.
    case stopped
    /// The phone couldn't record its screen.
    case failed
    /// This Mac can't show the video.
    case unreadable
    /// The phone isn't connected, so it was never asked.
    case offline
    /// The session ended.
    case disconnected
    /// This Mac's user ended it.
    case cancelled

    init(_ reason: MirrorEnded.Reason) {
        self = switch reason {
        case .declined: .declined
        case .noAnswer: .noAnswer
        case .cannotAsk: .cannotAsk
        case .busy: .busy
        case .stopped: .stopped
        // A newer phone may know more reasons.
        case .failed, .unspecified, .UNRECOGNIZED: .failed
        }
    }
}
