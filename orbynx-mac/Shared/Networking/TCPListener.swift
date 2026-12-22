import Foundation
import Network
import Synchronization

/// Accepts inbound TCP connections on one port. Wraps an `NWListener`.
///
///     let listener = try TCPListener(port: 47000)
///     let port = try await listener.start()
///     for await connection in listener.connections { … }
///     listener.stop()
///
/// - Accepted connections arrive on `connections`, not started. The
///   consumer starts them, or closes them to refuse.
/// - With `localLinkOnly` (the default), only peers on the local link are
///   accepted, so the Mac is not reachable through a router or VPN.
/// - Once stopped or failed, the listener cannot be restarted: make a new
///   one. `connections` then finishes, and `failure` tells why it ended if
///   `stop` was not called.
/// - A listener accepts anyone. Connections are untrusted until the secure
///   session above them authenticates the peer.
nonisolated final class TCPListener: Sendable {
    /// Accepted connections, not started yet. Finishes when the listener
    /// stops or fails.
    let connections: AsyncStream<TCPConnection>

    private let listener: NWListener
    private let requestedPort: UInt16
    private let continuation: AsyncStream<TCPConnection>.Continuation
    private let queue = DispatchQueue(label: "com.orbynx.tcp.listener")
    private let endState = Mutex<NetworkError?>(nil)
    private let isStopped = Mutex(false)

    /// How many accepted connections may wait for the consumer. More are
    /// closed straight away.
    static let backlog = 4

    /// - Parameters:
    ///   - port: the TCP port, or 0 for any free port.
    ///   - localLinkOnly: accept only peers on the local link.
    init(port: UInt16, localLinkOnly: Bool = true) throws(NetworkError) {
        let parameters = TCPConnection.parameters()
        parameters.acceptLocalOnly = localLinkOnly
        // Lets a new listener take the port again right after the old one
        // stopped, while its closed connections are still in TIME_WAIT.
        parameters.allowLocalEndpointReuse = true

        let endpointPort: NWEndpoint.Port = port == 0 ? .any : NWEndpoint.Port(rawValue: port) ?? .any
        do {
            listener = try NWListener(using: parameters, on: endpointPort)
        } catch let error as NWError {
            throw NetworkError(error, port: port)
        } catch {
            throw .failed(error.localizedDescription)
        }
        requestedPort = port
        (connections, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingOldest(Self.backlog))
    }

    /// Why the listener ended on its own (the network went away, the port
    /// was lost). `nil` while it runs and after `stop`.
    var failure: NetworkError? {
        endState.withLock { $0 }
    }

    /// Starts listening and waits until connections can arrive.
    ///
    /// - Returns: the port the listener is bound to (useful for port 0).
    /// - Throws: `addressInUse` if the port is taken, `connectionClosed` if
    ///   `stop` was called first, `failed` for other errors, `timedOut`
    ///   after `timeout`. The listener is stopped after any error.
    func start(timeout: Duration = .seconds(10)) async throws(NetworkError) -> UInt16 {
        // A listener cancelled before it starts does not always report it.
        guard !isStopped.withLock({ $0 }) else { throw .connectionClosed }
        let listener = listener
        let queue = queue
        let continuation = continuation
        let requestedPort = requestedPort

        listener.newConnectionHandler = { connection in
            let wrapped = TCPConnection(connection)
            switch continuation.yield(wrapped) {
            case .enqueued: break
            // Backlog full or nobody listening: refuse the connection.
            case .dropped, .terminated: wrapped.close()
            @unknown default: wrapped.close()
            }
        }

        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (raw: CheckedContinuation<Result<UInt16, NetworkError>, Never>) in
                let done = OneShotContinuation(raw)
                listener.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .ready:
                        done.resume(.success(listener.port?.rawValue ?? requestedPort))
                    case .waiting(let nwError), .failed(let nwError):
                        let error = NetworkError(nwError, port: requestedPort)
                        if !done.resume(.failure(error)) {
                            // Failed after it was ready: record why.
                            self?.endState.withLock { $0 = $0 ?? error }
                        }
                        listener.cancel()
                    case .cancelled:
                        done.resume(.failure(.connectionClosed))
                        continuation.finish()
                    default:
                        break
                    }
                }
                queue.asyncAfter(deadline: .now() + timeout.timeInterval) {
                    if done.resume(.failure(.timedOut)) { listener.cancel() }
                }
                listener.start(queue: queue)
            }
        } onCancel: {
            listener.cancel()
        }
        return try result.get()
    }

    /// Stops accepting connections. Connections already accepted stay
    /// open; close them yourself. Safe to call more than once.
    func stop() {
        isStopped.withLock { $0 = true }
        listener.cancel()
        continuation.finish()
    }
}
