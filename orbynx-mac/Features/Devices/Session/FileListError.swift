import Foundation
import OrbynxProtocol

/// Why a phone's folder could not be listed.
nonisolated enum FileListError: Error, Equatable, Sendable {
    /// The phone's user has not allowed Orbynx to read the files.
    case noAccess
    /// There is no such folder, or no longer.
    case notFound
    /// Android doesn't let Orbynx read this folder, or the storage failed.
    case unreadable
    /// The phone is not connected, so it was never asked.
    case offline
    /// The session ended before the answer came.
    case disconnected
    case timedOut

    init(_ reason: FileListFailure.Reason) {
        self = switch reason {
        case .noAccess: .noAccess
        case .notFound: .notFound
        // A newer phone may know more reasons.
        case .unreadable, .unspecified, .UNRECOGNIZED: .unreadable
        }
    }
}

extension FileListError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noAccess: "On the phone, open Orbynx, tap this Mac and choose Allow Files. Then turn on All files access for Orbynx."
        case .notFound: "It may have been moved, renamed or deleted on the phone."
        case .unreadable: "Android keeps some folders private, such as the data of other apps."
        case .offline: "The files appear once the phone connects. This Mac doesn't save the list."
        case .disconnected: "The connection ended before the phone answered. If this happens every time, update Orbynx on the phone."
        case .timedOut: "The phone took too long to answer."
        }
    }
}
