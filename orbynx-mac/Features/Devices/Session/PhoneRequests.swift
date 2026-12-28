import Foundation
import OrbynxProtocol
import Synchronization

/// What this Mac gives its phones. Called off the main actor, and it always
/// has an answer.
nonisolated struct MacSharing: Sendable {
    /// This Mac now.
    var state: @Sendable () -> ComputerState
    /// One page of a folder: `files` or `filesFailed`.
    var list: @Sendable (FileListRequest) -> PeerMessage.Content
    /// The whole answer to a request for a file, one message after the other.
    /// It stops when `send` returns `false`.
    var read: @Sendable (FileDownloadRequest, _ send: (PeerMessage.Content) async -> Bool) async -> Void

    /// Says that nothing is shared.
    static let nothing = MacSharing(
        state: { ComputerState() },
        list: { .filesFailed(.init(id: $0.id, reason: .noAccess)) },
        read: { request, send in _ = await send(.downloadFailed(.init(id: request.id, reason: .noAccess))) }
    )
}

/// What a phone asks this Mac for in one session: its state, and its files.
///
/// Folders are answered one after the other, and so are files, next to
/// everything else. So a slow disk never holds up the heartbeat.
nonisolated final class PhoneRequests: Sendable {
    private struct State {
        /// Whether someone looks at this Mac on the phone. `nil` until the phone wants its state at all.
        var isLive: Bool?
        var lastSent: ComputerState?
        /// The files that the phone asked for and has not got yet.
        var openFiles: Set<Int32> = []
    }

    private let state = Mutex(State())
    private let sharing: MacSharing
    private let outbox: Outbox
    private let interval: Duration

    /// It is time to look whether this Mac's state changed.
    private let ticks = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    /// The newest matter most: the phone's user has moved on from the others.
    private let folders = AsyncStream<FileListRequest>.makeStream(bufferingPolicy: .bufferingNewest(8))
    private let files = AsyncStream<FileDownloadRequest>.makeStream()
    /// One for each part of a file that may wait to be sent. Without a limit,
    /// a slow network would fill the memory with the whole file.
    private let credits = AsyncStream<Void>.makeStream()

    /// - Parameter interval: how often this Mac's state is compared with what the phone knows.
    init(sharing: MacSharing, outbox: Outbox, interval: Duration = .seconds(3)) {
        (self.sharing, self.outbox, self.interval) = (sharing, outbox, interval)
        for _ in 0..<4 { credits.continuation.yield() }
    }

    /// - Returns: `false` if the message is not a request for something of this Mac.
    /// - Throws: `unexpectedMessage` if the phone breaks the contract. The session must end then.
    func handle(_ message: PeerMessage.Content) throws(SecureChannelError) -> Bool {
        switch message {
        case .watchComputer(let request):
            state.withLock { ($0.isLive, $0.lastSent) = (request.live, nil) }
            ticks.continuation.yield()
        case .listFiles(let request):
            guard request.hasPage else { throw .unexpectedMessage }
            folders.continuation.yield(request)
        case .downloadFile(let request):
            let isAccepted = state.withLock {
                $0.openFiles.count < FileDownloadRequest.maxOpen && $0.openFiles.insert(request.id).inserted
            }
            guard isAccepted else { throw .unexpectedMessage }
            files.continuation.yield(request)
        case .cancelDownload(let request):
            state.withLock { _ = $0.openFiles.remove(request.id) }
        default:
            return false
        }
        return true
    }

    /// Answers until cancelled.
    @concurrent func run() async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [ticks, interval] in
                while (try? await Task.sleep(for: interval)) != nil { ticks.continuation.yield() }
            }
            group.addTask { for await _ in self.ticks.stream { self.publish() } }
            group.addTask { for await request in self.folders.stream { self.outbox.yield(self.sharing.list(request)) } }
            group.addTask { for await request in self.files.stream { await self.send(request) } }
        }
    }

    /// Sends this Mac's state if it is news for the phone.
    private func publish() {
        guard let isLive = state.withLock({ $0.isLive }) else { return }
        let now = sharing.state()
        let isNews = state.withLock { state in
            let isNews = state.lastSent.map { isLive ? $0 != now : $0.essentials != now.essentials } ?? true
            if isNews { state.lastSent = now }
            return isNews
        }
        if isNews { outbox.yield(.computerState(now)) }
    }

    private func send(_ request: FileDownloadRequest) async {
        guard isOpen(request.id) else { return }
        await sharing.read(request) { message in
            guard isOpen(request.id), await hasRoom() else { return false }
            // The phone may have cancelled it meanwhile. Another file can use the room.
            guard isOpen(request.id) else {
                credits.continuation.yield()
                return false
            }
            // Before the last message, because the phone may use it for the next request at once.
            switch message {
            case .fileEnd, .downloadFailed: close(request.id)
            default: break
            }
            outbox.yield(message) { [credits] in credits.continuation.yield() }
            return true
        }
        close(request.id)
    }

    /// Waits until another part may wait to be sent. `false` if the session is over.
    private func hasRoom() async -> Bool {
        for await _ in credits.stream { return true }
        return false
    }

    /// Whether the phone still wants it.
    private func isOpen(_ id: Int32) -> Bool { state.withLock { $0.openFiles.contains(id) } }
    private func close(_ id: Int32) { state.withLock { _ = $0.openFiles.remove(id) } }
}
