import Foundation
import Network

/// One TCP connection, carrying `MessageFrame`s. Wraps an `NWConnection`.
///
/// An inbound connection comes from `TCPListener.connections`. An outbound
/// one is made with `TCPConnection(host:port:)` or `TCPConnection(to:)`.
/// Either way, call `start` once, then `send` and `receive` whole messages.
///
/// - Everything received is untrusted: frames are length-checked before any
///   payload is read, and a payload is never larger than
///   `MessageFrame.maxPayloadLength`.
/// - Only one task may call `receive` at a time. `send` may be called from
///   several tasks: each frame goes out in one write, so frames never
///   interleave.
/// - Cancelling a task that waits in `start`, `send` or `receive` closes the
///   connection, and so does a `receive` timeout. A closed connection stays
///   closed: make a new one to reconnect.
/// - The transport is plain TCP. It does not encrypt or authenticate. The
///   secure session runs on top of it.
nonisolated final class TCPConnection: Sendable {
    /// The peer as `host:port`, for logs and display. Not an identity: any
    /// device can claim any address.
    let remoteAddress: String

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "com.orbynx.tcp.connection")

    /// Wraps a connection that has not been started.
    init(_ connection: NWConnection) {
        self.connection = connection
        remoteAddress = Self.describe(connection.endpoint)
    }

    /// An outbound connection to `host:port`. Call `start` to connect.
    convenience init(host: String, port: UInt16) throws(NetworkError) {
        guard !host.isEmpty, let port = NWEndpoint.Port(rawValue: port), port != .any else {
            throw .failed("invalid address \(host):\(port)")
        }
        self.init(NWConnection(host: NWEndpoint.Host(host), port: port, using: Self.parameters()))
    }

    /// An outbound connection to a Bonjour service. The system looks up its
    /// address. Call `start` to connect.
    convenience init(to endpoint: NWEndpoint) {
        self.init(NWConnection(to: endpoint, using: Self.parameters()))
    }

    /// TCP options both directions use: no Nagle delay (messages are small
    /// and interactive) and keepalive, so a peer that vanished without
    /// closing (Wi-Fi dropped, phone asleep) is detected.
    static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 15
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        return NWParameters(tls: nil, tcp: tcp)
    }

    /// Starts the connection and waits until it is ready to send and
    /// receive. Call once.
    ///
    /// - Throws: `timedOut` after `timeout`, `connectionRefused` if nothing
    ///   listens at the address, `connectionClosed` if it was closed first.
    ///   The connection is closed after any error.
    func start(timeout: Duration = .seconds(10)) async throws(NetworkError) {
        let connection = connection
        let queue = queue
        try await waitForCompletion { (done: OneShotContinuation<Result<Void, NetworkError>>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    done.resume(.success(()))
                case .waiting(let error), .failed(let error):
                    // An outbound connection waits when it cannot connect
                    // (refused, no route). Fail now; reconnecting is up to
                    // the caller.
                    done.resume(.failure(NetworkError(error)))
                    connection.cancel()
                case .cancelled:
                    done.resume(.failure(.connectionClosed))
                default:
                    break
                }
            }
            queue.asyncAfter(deadline: .now() + timeout.timeInterval) {
                if done.resume(.failure(.timedOut)) { connection.cancel() }
            }
            connection.start(queue: queue)
        }
    }

    /// Sends `payload` as one frame and waits until the system has taken it.
    ///
    /// - Throws: `emptyFrame` or `frameTooLarge` (nothing is sent),
    ///   `connectionClosed` if the connection is closed.
    func send(_ payload: Data) async throws(NetworkError) {
        let frame = try MessageFrame.encode(payload)
        let connection = connection
        try await waitForCompletion { (done: OneShotContinuation<Result<Void, NetworkError>>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                done.resume(error.map { .failure(NetworkError($0)) } ?? .success(()))
            })
        }
    }

    /// Waits for the next frame and returns its payload.
    ///
    /// - Parameter timeout: the whole frame must arrive within this time, so
    ///   a peer cannot hold the connection open by sending a byte at a time.
    /// - Throws: `timedOut` (the connection is then closed),
    ///   `connectionClosed` if the peer closed it, also in the middle of a
    ///   frame, `emptyFrame` or `frameTooLarge` for an invalid header.
    func receive(timeout: Duration) async throws(NetworkError) -> Data {
        let deadline = DispatchTime.now() + timeout.timeInterval
        let header = try await read(exactly: MessageFrame.headerLength, by: deadline)
        let length: Int
        do throws(NetworkError) {
            length = try MessageFrame.payloadLength(header: header)
        } catch {
            // The stream cannot be resynchronised after a bad header.
            close()
            throw error
        }
        return try await read(exactly: length, by: deadline)
    }

    /// Closes the connection. Pending and later calls fail with
    /// `connectionClosed`. Safe to call more than once.
    func close() {
        connection.cancel()
    }

    // MARK: - Private

    private func read(exactly count: Int, by deadline: DispatchTime) async throws(NetworkError) -> Data {
        let connection = connection
        let queue = queue
        return try await waitForCompletion { (done: OneShotContinuation<Result<Data, NetworkError>>) in
            queue.asyncAfter(deadline: deadline) {
                if done.resume(.failure(.timedOut)) { connection.cancel() }
            }
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let error {
                    done.resume(.failure(NetworkError(error)))
                } else if let data, data.count == count {
                    done.resume(.success(data))
                } else {
                    // End of stream before `count` bytes: the peer closed.
                    done.resume(.failure(.connectionClosed))
                }
            }
        }
    }

    /// Runs `body`, which hands its continuation to Network framework
    /// callbacks, and waits for the first outcome. Task cancellation closes
    /// the connection, which makes the pending callback report an error.
    private func waitForCompletion<Value: Sendable>(
        _ body: (OneShotContinuation<Result<Value, NetworkError>>) -> Void
    ) async throws(NetworkError) -> Value {
        let connection = connection
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                body(OneShotContinuation(continuation))
            }
        } onCancel: {
            connection.cancel()
        }
        return try result.get()
    }

    private static func describe(_ endpoint: NWEndpoint) -> String {
        guard case .hostPort(let host, let port) = endpoint else { return endpoint.debugDescription }
        switch host {
        case .ipv4(let address): return "\(address):\(port.rawValue)"
        case .ipv6(let address): return "[\(address)]:\(port.rawValue)"
        case .name(let name, _): return "\(name):\(port.rawValue)"
        @unknown default: return endpoint.debugDescription
        }
    }
}

extension Duration {
    /// Seconds as a `TimeInterval`, for Dispatch deadlines.
    nonisolated var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
