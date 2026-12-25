import Foundation
import OrbynxProtocol

/// Why a file could not be downloaded from a phone.
nonisolated enum FileTransferError: Error, Equatable, Sendable {
    /// The phone's user has not allowed Orbynx to read the files.
    case noAccess
    /// There is no such file, or no longer.
    case notFound
    /// Android doesn't let Orbynx read this file, or the storage failed.
    case unreadable
    /// The file changed on the phone, so its parts don't fit together.
    case changed
    /// The phone is not connected, so it was never asked.
    case offline
    /// The session ended before the file was complete.
    case disconnected
    /// The phone is connected but sent nothing for a long time.
    case timedOut
    /// This Mac could not save it, with the reason.
    case notSaved(String)
    case cancelled

    init(_ reason: FileDownloadFailure.Reason) {
        self = switch reason {
        case .noAccess: .noAccess
        case .notFound: .notFound
        case .changed: .changed
        // A newer phone may know more reasons.
        case .unreadable, .unspecified, .UNRECOGNIZED: .unreadable
        }
    }

    init(_ error: FileListError) {
        self = switch error {
        case .noAccess: .noAccess
        case .notFound: .notFound
        case .unreadable: .unreadable
        case .offline: .offline
        case .disconnected: .disconnected
        case .timedOut: .timedOut
        }
    }

    /// Any other error comes from this Mac's disk.
    init(_ error: any Error) {
        self = switch error {
        case let error as FileTransferError: error
        case let error as FileListError: .init(error)
        case is CancellationError: .cancelled
        default: .notSaved(error.localizedDescription)
        }
    }
}

extension FileTransferError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noAccess: "Allow Files for this Mac in Orbynx on the phone"
        case .notFound: "It is no longer on the phone"
        case .unreadable: "The phone couldn't read it"
        case .changed: "It changed on the phone meanwhile"
        case .offline: "The phone isn't connected"
        case .disconnected: "The phone ended the connection. Update Orbynx on it"
        case .timedOut: "The phone stopped sending"
        case .notSaved(let reason): reason
        case .cancelled: "Cancelled"
        }
    }
}
