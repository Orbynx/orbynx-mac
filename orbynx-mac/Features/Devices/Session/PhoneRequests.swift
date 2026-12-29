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
    /// Answers a request for a file.
    var read: FileLine.Read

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
    }

    private let state = Mutex(State())
    private let sharing: MacSharing
    private let outbox: Outbox
    private let interval: Duration

    /// It is time to look whether this Mac's state changed.
    private let ticks = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    /// The newest matter most: the phone's user has moved on from the others.
    private let folders = AsyncStream<FileListRequest>.makeStream(bufferingPolicy: .bufferingNewest(8))
    private let files: FileLine

    /// - Parameter interval: how often this Mac's state is compared with what the phone knows.
    init(sharing: MacSharing, outbox: Outbox, interval: Duration = .seconds(3)) {
        (self.sharing, self.outbox, self.interval) = (sharing, outbox, interval)
        files = FileLine(outbox: outbox)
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
        case .downloadFile(let request): try files.add(request)
        case .cancelDownload(let request): files.cancel(request.id)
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
            group.addTask { await self.files.run(self.sharing.read) }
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
}
