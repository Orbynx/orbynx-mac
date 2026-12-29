import Foundation
import OrbynxProtocol
import Synchronization

/// Takes the content of one file while it arrives. Called one at a time, off
/// the main actor. An error ends the transfer and tells the phone to stop.
nonisolated protocol FileReceiver: AnyObject, Sendable {
    /// Once, before the first bytes.
    func start(_ file: FileStart) throws(FileTransferError)
    func write(_ bytes: Data) throws(FileTransferError)
}

/// The files that a phone sends in one session. It checks that each gets
/// exactly the bytes that were announced.
///
/// The phone still sends a little after a cancel. What belongs to a transfer
/// that is over is ignored.
nonisolated final class FileTransfers: Sendable {
    typealias Outcome = Result<Void, FileTransferError>

    private struct Transfer {
        let offset: Int64
        /// The phone names a file that it offered.
        let isOffered: Bool
        let receiver: any FileReceiver
        let continuation: CheckedContinuation<Outcome, Never>
        /// How many bytes are still to come. `nil` before the start.
        var missing: Int64?
    }

    private let transfers = Mutex<[Int32: Transfer]>([:])
    private let send: @Sendable (PeerMessage.Content) -> Void

    init(send: @escaping @Sendable (PeerMessage.Content) -> Void) { self.send = send }

    /// `continuation` is resumed when the transfer is over, for any reason.
    func add(
        _ id: Int32, from offset: Int64, isOffered: Bool = false, to receiver: any FileReceiver, _ continuation: CheckedContinuation<Outcome, Never>
    ) {
        transfers.withLock { $0[id] = Transfer(offset: offset, isOffered: isOffered, receiver: receiver, continuation: continuation) }
    }

    /// Stops a transfer, also on the phone. Does nothing if it is over.
    func cancel(_ id: Int32, because error: FileTransferError = .cancelled) {
        if finish(id, .failure(error)) { send(.cancelDownload(.init(id: id))) }
    }

    /// The session is over.
    func end() {
        for id in transfers.withLock({ Array($0.keys) }) { finish(id, .failure(.disconnected)) }
    }

    /// - Returns: `false` if the message is not about the content of a file.
    /// - Throws: `unexpectedMessage` if the phone breaks the contract. The
    ///   session must end then.
    func handle(_ message: PeerMessage.Content) throws(SecureChannelError) -> Bool {
        switch message {
        case .fileStart(let start):
            let receiver = try transfers.withLock { transfers throws(SecureChannelError) -> (any FileReceiver)? in
                guard let transfer = transfers[start.id] else { return nil }
                guard transfer.missing == nil, start.modified >= 0, start.size >= transfer.offset,
                      !transfer.isOffered || start.hasValidPath else { throw .unexpectedMessage }
                transfers[start.id]?.missing = start.size - transfer.offset
                return transfer.receiver
            }
            deliver(start.id) { () throws(FileTransferError) in try receiver?.start(start) }
        case .fileData(let data):
            guard !data.content.isEmpty else { throw .unexpectedMessage }
            let receiver = try transfers.withLock { transfers throws(SecureChannelError) -> (any FileReceiver)? in
                guard let transfer = transfers[data.id] else { return nil }
                guard let missing = transfer.missing, missing >= data.content.count else { throw .unexpectedMessage }
                transfers[data.id]?.missing = missing - Int64(data.content.count)
                return transfer.receiver
            }
            // Not under the lock: a slow disk must not hold up a cancel.
            deliver(data.id) { () throws(FileTransferError) in try receiver?.write(data.content) }
        case .fileEnd(let end):
            let isComplete = transfers.withLock { $0[end.id].map { $0.missing == 0 } ?? true }
            guard isComplete else { throw .unexpectedMessage }
            finish(end.id, .success(()))
        case .downloadFailed(let failure):
            finish(failure.id, .failure(FileTransferError(failure.reason)))
        default:
            return false
        }
        return true
    }

    private func deliver(_ id: Int32, _ body: () throws(FileTransferError) -> Void) {
        do { try body() } catch { cancel(id, because: error) }
    }

    @discardableResult
    private func finish(_ id: Int32, _ outcome: Outcome) -> Bool {
        guard let transfer = transfers.withLock({ $0.removeValue(forKey: id) }) else { return false }
        transfer.continuation.resume(returning: outcome)
        return true
    }
}
