import Foundation
import Network

/// Errors raised by the TCP transport (`TCPListener`, `TCPConnection`,
/// `MessageFrame`).
nonisolated enum NetworkError: Error, Equatable, Sendable {
    /// Another socket already uses the port the listener asked for.
    case addressInUse(port: UInt16)
    /// The remote host refused the connection (nothing listens there).
    case connectionRefused
    /// The connection or listener was closed: by the peer, by this side,
    /// or because the task waiting on it was cancelled.
    case connectionClosed
    /// The operation did not finish before its deadline.
    case timedOut
    /// A frame payload is larger than `MessageFrame.maxPayloadLength`.
    case frameTooLarge(Int)
    /// A frame with no payload. Every frame carries at least one byte.
    case emptyFrame
    /// The network is unavailable, or the system reported another error.
    /// The text is for logs and the UI only; do not match on it.
    case failed(String)
}

extension NetworkError {
    /// Maps a Network framework error. `port` is the listener port, used for
    /// `addressInUse`.
    nonisolated init(_ error: NWError, port: UInt16 = 0) {
        switch error {
        case .posix(.EADDRINUSE):
            self = .addressInUse(port: port)
        case .posix(.ECONNREFUSED):
            self = .connectionRefused
        case .posix(.ETIMEDOUT):
            self = .timedOut
        case .posix(.ECANCELED), .posix(.ECONNRESET), .posix(.ECONNABORTED),
             .posix(.EPIPE), .posix(.ENOTCONN), .posix(.ESHUTDOWN):
            self = .connectionClosed
        default:
            self = .failed(error.debugDescription)
        }
    }
}

extension NetworkError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .addressInUse(let port):
            return "Port \(port) is already in use by another app."
        case .connectionRefused:
            return "The other device refused the connection."
        case .connectionClosed:
            return "The connection was closed."
        case .timedOut:
            return "The connection timed out."
        case .frameTooLarge(let size):
            return "A message of \(size) bytes is larger than the \(MessageFrame.maxPayloadLength)-byte limit."
        case .emptyFrame:
            return "An empty message was received."
        case .failed(let detail):
            return "The network failed: \(detail)"
        }
    }
}
