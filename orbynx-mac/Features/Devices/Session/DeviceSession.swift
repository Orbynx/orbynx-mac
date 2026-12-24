import Foundation

/// An open, encrypted session with one linked phone. This Mac always opens it.
final class DeviceSession {
    enum Failure: Error {
        /// The phone proved its identity, and says that it removed this Mac.
        case notLinked
    }

    /// Something the phone published because this Mac subscribed to it. Validated.
    enum Report: Equatable {
        case battery(BatteryStatus)
        case screenTime(ScreenTime)
        case notificationSync(NotificationSync)
        case notificationPosted(PhoneNotification)
        case notificationsRemoved([String])
    }

    /// Tells it apart from earlier sessions with the same phone.
    let id = UUID()
    /// What the phone says about itself now. Validated.
    let phone: DeviceDetails

    private let channel: SecureChannel
    /// One task sends, because Noise messages must leave in the order they
    /// were encrypted.
    private let outbox: AsyncStream<PeerMessage>
    private let queue: AsyncStream<PeerMessage>.Continuation

    /// Who waits for the answer to each request for a folder, by its id.
    private var fileRequests: [Int: CheckedContinuation<Result<Page<FileEntry>, FileListError>, Never>] = [:]
    private var lastFileRequest = 0

    /// A picture of a notification. Without `data`, the phone has it no more.
    struct Picture {
        let data: Data?
    }

    /// Who waits for the result of each command, by its request number.
    private var commands: [Int: CheckedContinuation<Result<Void, NotificationActionError>, Never>] = [:]
    private var lastCommand = 0
    /// Who waits for each picture, by its id.
    private var pictures: [String: CheckedContinuation<Result<Picture, NotificationActionError>, Never>] = [:]
    /// Commands and pictures that the phone has not answered. It also counts
    /// those that nobody waits for any more, because the phone does too.
    private var openRequests = 0
    /// Those that would be too many at once.
    private var waitingRequests: [PeerMessage] = []

    /// The files on their way. Handled off the main actor.
    private let transfers: FileTransfers
    private var lastTransfer = 0
    private var onReport: (Report) -> Void = { _ in }
    private var isOver = false

    private init(channel: SecureChannel, phone: DeviceDetails) {
        self.channel = channel
        self.phone = phone
        (outbox, queue) = AsyncStream.makeStream()
        transfers = FileTransfers { [queue] in queue.yield($0) }
    }

    /// Greets the phone at the other end of `channel`, whose handshake proved
    /// that it holds the key pinned for `device`. Closes `channel` if it fails.
    ///
    /// - Throws: `Failure.notLinked` if the phone removed this Mac.
    static func open(
        on channel: SecureChannel, with device: LinkedDevice, thisMac: DeviceDescription
    ) async throws -> DeviceSession {
        do {
            try await channel.send(.hello(thisMac))
            switch try await channel.receive(timeout: .seconds(10)) {
            case .hello(let phone) where phone.id == device.id && phone.kind == device.kind.rawValue:
                let details = DeviceDetails(name: phone.name, model: phone.model, operatingSystem: phone.os, kind: device.kind)
                return DeviceSession(channel: channel, phone: try details.validated())
            case .notLinked:
                throw Failure.notLinked
            default:
                throw SecureChannelError.unexpectedMessage
            }
        } catch {
            channel.close()
            throw error
        }
    }

    /// Keeps the session until it ends or the task is cancelled, then closes
    /// it. Call it once.
    ///
    /// - Parameters:
    ///   - pingInterval: shared contract, like `silence`.
    ///   - silence: how long the phone may say nothing.
    ///   - onReport: called with everything the phone publishes.
    /// - Throws: why it ended. `Failure.notLinked` if the phone removed this Mac.
    func run(
        pingInterval: Duration = .seconds(10), silence: Duration = .seconds(25), onReport: @escaping (Report) -> Void = { _ in }
    ) async throws {
        defer {
            channel.close()
            isOver = true
            transfers.end()
            for id in fileRequests.keys { answerFileRequest(id, with: .failure(.disconnected)) }
            for id in commands.keys { answerCommand(id, with: .failure(.disconnected)) }
            for id in pictures.keys { answerPicture(id, with: .failure(.disconnected)) }
        }
        self.onReport = onReport
        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            group.addTask { [outbox, channel] in
                for await message in outbox { try await channel.send(message) }
                // `unlink` was the last message. The phone hangs up when it
                // has read it: closing first could destroy it on its way.
                try await Task.sleep(for: .seconds(2))
            }
            group.addTask { [queue] in
                while true {
                    try await Task.sleep(for: pingInterval)
                    queue.yield(.ping)
                }
            }
            // Not on the main actor: a file comes in hundreds of messages each
            // second. While one is written to the disk, nothing more is read,
            // so the phone never sends faster than this Mac can save.
            group.addTask { [channel, transfers] in
                while true {
                    let message = try await channel.receive(timeout: silence)
                    if try !transfers.handle(message) { try await self.handle(message) }
                }
            }
            try await group.next()
        }
    }

    /// Everything but the content of files. On the main actor, like everyone
    /// who waits for an answer.
    private func handle(_ message: PeerMessage) throws {
        switch message {
        case .pong: break
        case .battery(let status) where status.isValid: onReport(.battery(status))
        case .screenTime(let screenTime) where screenTime.isValid: onReport(.screenTime(screenTime))
        case .files(let list) where list.isValid: answerFileRequest(list.id, with: .success(list.page))
        case .filesFailed(let failure): answerFileRequest(failure.id, with: .failure(FileListError(failure.reason)))
        case .notificationSync(let sync) where sync.isValid: onReport(.notificationSync(sync))
        case .notificationPosted(let notification) where notification.isValid: onReport(.notificationPosted(notification))
        case .notificationsRemoved(let ids): onReport(.notificationsRemoved(ids))
        case .notificationResult(let result):
            requestAnswered()
            answerCommand(result.request, with: result.failure.map { .failure(.init($0)) } ?? .success(()))
        case .image(let image) where image.isValid:
            requestAnswered()
            answerPicture(image.id, with: .success(.init(data: image.png)))
        case .notLinked: throw Failure.notLinked
        default: throw SecureChannelError.unexpectedMessage
        }
    }

    /// Asks the phone for the current value of `topics`, and for every change.
    /// It replaces the last subscription. Calling it again refreshes them.
    func subscribe(to topics: [ReportTopic] = ReportTopic.allCases) {
        queue.yield(.subscribe(topics.map(\.rawValue)))
    }

    /// Asks the phone for one page of a folder. Needs `run`, which reads the answer.
    ///
    /// - Parameter path: from the top of the phone's storage. Empty for the top.
    func files(
        in path: String, page: PageRequest, timeout: Duration = .seconds(15)
    ) async throws(FileListError) -> Page<FileEntry> {
        guard !isOver else { throw .disconnected }
        lastFileRequest += 1
        let id = lastFileRequest
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerFileRequest(id, with: .failure(.timedOut))
        }
        defer { deadline.cancel() }
        return try await withCheckedContinuation { continuation in
            fileRequests[id] = continuation
            queue.yield(.listFiles(.init(id: id, path: path, page: page)))
        }.get()
    }

    /// Does nothing if nobody waits any more: the answer came after the deadline.
    private func answerFileRequest(_ id: Int, with result: Result<Page<FileEntry>, FileListError>) {
        fileRequests.removeValue(forKey: id)?.resume(returning: result)
    }

    /// Asks the phone to do something with its notifications, and waits until it
    /// has. Needs `run`, and a phone that has sent a `notificationSync`: an
    /// older one would end the session.
    ///
    /// - Parameter command: makes the message for a request number.
    func perform(timeout: Duration = .seconds(15), _ command: (Int) -> PeerMessage) async throws(NotificationActionError) {
        guard !isOver else { throw .disconnected }
        lastCommand += 1
        let id = lastCommand
        let message = command(id)
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerCommand(id, with: .failure(.timedOut))
        }
        defer { deadline.cancel() }
        try await withCheckedContinuation { continuation in
            commands[id] = continuation
            request(message)
        }.get()
    }

    /// Asks the phone for a picture of a notification. The same rules as for
    /// `perform`. Ask for each only once at a time.
    func picture(_ id: String, timeout: Duration = .seconds(15)) async throws(NotificationActionError) -> Picture {
        guard !isOver, pictures[id] == nil else { throw .disconnected }
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerPicture(id, with: .failure(.timedOut))
        }
        defer { deadline.cancel() }
        return try await withCheckedContinuation { continuation in
            pictures[id] = continuation
            request(.loadImage(id: id))
        }.get()
    }

    private func answerCommand(_ id: Int, with result: Result<Void, NotificationActionError>) {
        commands.removeValue(forKey: id)?.resume(returning: result)
    }

    private func answerPicture(_ id: String, with result: Result<Picture, NotificationActionError>) {
        pictures.removeValue(forKey: id)?.resume(returning: result)
    }

    private func request(_ message: PeerMessage) {
        guard openRequests < NotificationResult.maxOpen else { return waitingRequests.append(message) }
        openRequests += 1
        queue.yield(message)
    }

    private func requestAnswered() {
        openRequests = max(0, openRequests - 1)
        if !waitingRequests.isEmpty { request(waitingRequests.removeFirst()) }
    }

    /// Asks the phone for a file, and hands its content to `receiver` as it
    /// arrives. Needs `run`. The phone sends one file after the other, so this
    /// can wait for others. At most `FileDownloadRequest.maxOpen` at once.
    ///
    /// Cancelling the task stops the phone too. `receiver` can still get one
    /// last part then, and after an error.
    ///
    /// - Parameters:
    ///   - path: from the top of the phone's storage.
    ///   - offset: where to start, if `receiver` has the first part already.
    func download(_ path: String, from offset: Int64, to receiver: any FileReceiver) async throws(FileTransferError) {
        guard !isOver else { throw .disconnected }
        lastTransfer += 1
        let id = lastTransfer
        try await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                transfers.add(id, from: offset, to: receiver, continuation)
                queue.yield(.downloadFile(.init(id: id, path: path, offset: offset)))
                // Cancelled before it was added.
                if Task.isCancelled { transfers.cancel(id) }
            }
        } onCancel: {
            transfers.cancel(id)
        }.get()
    }

    /// Tells the phone that it is not linked any more, then ends the session.
    /// Works before `run` too, which then sends only this.
    func unlink() {
        queue.yield(.notLinked)
        queue.finish()
    }
}
