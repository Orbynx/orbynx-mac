import Foundation
import OrbynxProtocol

/// How an offer of files to a phone ended.
nonisolated enum OfferEnd: Equatable, Sendable {
    /// The phone saved all files but the skipped ones, which this Mac couldn't read.
    case complete(skipped: Int)
    /// The phone's user didn't want them.
    case declined
    /// The phone's user stopped it later.
    case stopped
    case noSpace
    /// The phone couldn't save them.
    case failed
    /// The phone isn't connected, or can't take files. It was never asked.
    case offline
    /// The session ended. The same offer can go on in the next one.
    case disconnected
    /// This Mac's user stopped it.
    case withdrawn

    init(_ ended: OfferEnded) {
        self = switch ended.reason {
        case .complete: .complete(skipped: Int(ended.skipped))
        case .declined: .declined
        case .stopped: .stopped
        case .noSpace: .noSpace
        // A newer phone may know more reasons.
        case .failed, .unspecified, .UNRECOGNIZED: .failed
        }
    }
}
