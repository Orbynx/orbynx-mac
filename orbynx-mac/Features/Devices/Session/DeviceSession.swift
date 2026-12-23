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
        defer { channel.close() }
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
            group.addTask { [channel] in
                while true {
                    switch try await channel.receive(timeout: silence) {
                    case .pong: break
                    case .battery(let status) where status.isValid: onReport(.battery(status))
                    case .screenTime(let screenTime) where screenTime.isValid: onReport(.screenTime(screenTime))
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

    /// Tells the phone that it is not linked any more, then ends the session.
    /// Works before `run` too, which then sends only this.
    func unlink() {
        queue.yield(.notLinked)
        queue.finish()
    }
}
