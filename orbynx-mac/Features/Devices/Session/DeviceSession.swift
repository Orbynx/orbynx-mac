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
    }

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
    private var isOver = false

    private init(channel: SecureChannel, phone: DeviceDetails) {
        self.channel = channel
        self.phone = phone
        (outbox, queue) = AsyncStream.makeStream()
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
            for id in fileRequests.keys { answerFileRequest(id, with: .failure(.disconnected)) }
        }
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
            // On the main actor, like everyone who waits for an answer.
            group.addTask { @MainActor [channel] in
                while true {
                    switch try await channel.receive(timeout: silence) {
                    case .pong: break
                    case .battery(let status) where status.isValid: onReport(.battery(status))
                    case .screenTime(let screenTime) where screenTime.isValid: onReport(.screenTime(screenTime))
                    case .files(let list) where list.isValid: self.answerFileRequest(list.id, with: .success(list.page))
                    case .filesFailed(let failure): self.answerFileRequest(failure.id, with: .failure(FileListError(failure.reason)))
                    case .notLinked: throw Failure.notLinked
                    default: throw SecureChannelError.unexpectedMessage
                    }
                }
            }
            try await group.next()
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

    /// Tells the phone that it is not linked any more, then ends the session.
    /// Works before `run` too, which then sends only this.
    func unlink() {
        queue.yield(.notLinked)
        queue.finish()
    }
}
