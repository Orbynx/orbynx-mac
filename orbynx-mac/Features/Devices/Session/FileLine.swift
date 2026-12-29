import OrbynxProtocol
import Synchronization

/// Sends the files that a phone asked for, one after the other, next to
/// everything else. So a slow disk never holds up the heartbeat.
nonisolated final class FileLine: Sendable {
    /// Sends the whole answer to a request, one message after the other. It
    /// stops when `send` returns `false`.
    typealias Read = @Sendable (FileDownloadRequest, _ send: (PeerMessage.Content) async -> Bool) async -> Void

    /// The requests that are not answered yet.
    private let open = Mutex<Set<Int32>>([])
    private let requests = AsyncStream<FileDownloadRequest>.makeStream()
    /// One for each part of a file that may wait to be sent. Without a limit,
    /// a slow network would fill the memory with the whole file.
    private let credits = AsyncStream<Void>.makeStream()
    private let outbox: Outbox

    init(outbox: Outbox) {
        self.outbox = outbox
        for _ in 0..<4 { credits.continuation.yield() }
    }

    /// - Throws: `unexpectedMessage` if the phone asks for too much, or uses an id twice.
    func add(_ request: FileDownloadRequest) throws(SecureChannelError) {
        let isAccepted = open.withLock { $0.count < FileDownloadRequest.maxOpen && $0.insert(request.id).inserted }
        guard isAccepted else { throw .unexpectedMessage }
        requests.continuation.yield(request)
    }

    /// Stops a file between two parts.
    /// - Returns: `false` if it isn't open here.
    @discardableResult
    func cancel(_ id: Int32) -> Bool { open.withLock { $0.remove(id) != nil } }

    /// Answers until cancelled.
    @concurrent func run(_ read: Read) async {
        for await request in requests.stream { await answer(request, read) }
    }

    private func answer(_ request: FileDownloadRequest, _ read: Read) async {
        guard isOpen(request.id) else { return }
        await read(request) { message in
            guard isOpen(request.id), await hasRoom() else { return false }
            // The phone may have cancelled it meanwhile. Another file can use the room.
            guard isOpen(request.id) else {
                credits.continuation.yield()
                return false
            }
            // Before the last message, because the phone may use it for the next request at once.
            switch message {
            case .fileEnd, .downloadFailed: cancel(request.id)
            default: break
            }
            outbox.yield(message) { [credits] in credits.continuation.yield() }
            return true
        }
        cancel(request.id)
    }

    /// Waits until another part may wait to be sent. `false` if the session is over.
    private func hasRoom() async -> Bool {
        for await _ in credits.stream { return true }
        return false
    }

    /// Whether the phone still wants it.
    private func isOpen(_ id: Int32) -> Bool { open.withLock { $0.contains(id) } }
}
