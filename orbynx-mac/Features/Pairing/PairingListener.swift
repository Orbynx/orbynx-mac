import Foundation
import Observation
import os

/// Listens for the phone's TCP connection while "Link New Device" is open.
///
/// The Link screen starts it before it shows a QR code, so the endpoint in
/// the code is already accepting connections, and stops it when the screen
/// closes: the Mac is reachable for pairing only while the user is pairing.
///
/// - **One device at a time.** While a connection is open, further ones
///   are closed straight away.
/// - **Idle connections are dropped.** A connection that sends no complete
///   frame within `idleTimeout` is closed.
/// - **Test exchange only, for now.** Every frame received is sent back
///   unchanged, so the Android app can check the round trip. The pairing
///   handshake replaces this: nothing received here reaches
///   `PairingService` yet, and nothing here is trusted.
///
/// Main-actor isolated (project default) and `@Observable`, so the Link
/// screen can show `status` and `connectedPeer`.
@Observable
final class PairingListener {
    enum Status: Equatable {
        case stopped
        case starting
        case listening(port: UInt16)
        case failed(NetworkError)
    }

    /// The port Android connects to. Fixed for now so a test client can
    /// hard-code it. The QR payload carries the port the listener is bound
    /// to, so this can change without breaking Android.
    static let defaultPort: UInt16 = 47000

    private(set) var status = Status.stopped
    /// `host:port` of the device connected right now, if any. Shown to the
    /// user; not an identity.
    private(set) var connectedPeer: String?

    @ObservationIgnored private let port: UInt16
    @ObservationIgnored private let localLinkOnly: Bool
    @ObservationIgnored private let idleTimeout: Duration
    @ObservationIgnored private var listener: TCPListener?
    @ObservationIgnored private var startTask: Task<Result<UInt16, NetworkError>, Never>?
    @ObservationIgnored private var acceptTask: Task<Void, Never>?
    @ObservationIgnored private var activeConnection: TCPConnection?
    @ObservationIgnored private var connectionTask: Task<Void, Never>?
    /// Bumped by `stop`, so a start still in flight knows it was abandoned.
    @ObservationIgnored private var generation = 0

    private static let log = Logger(subsystem: "com.orbynx", category: "pairing-listener")

    /// - Parameters:
    ///   - port: the TCP port, or 0 for any free port (tests).
    ///   - localLinkOnly: accept only peers on the local link. Tests turn it
    ///     off to connect over loopback.
    ///   - idleTimeout: how long a connection may go without a complete frame.
    init(port: UInt16 = PairingListener.defaultPort, localLinkOnly: Bool = true, idleTimeout: Duration = .seconds(30)) {
        self.port = port
        self.localLinkOnly = localLinkOnly
        self.idleTimeout = idleTimeout
    }

    /// Starts listening, or returns the port if it is already listening or
    /// starting.
    ///
    /// - Returns: the port connections are accepted on.
    /// - Throws: `addressInUse` if the port is taken, `connectionClosed` if
    ///   `stop` was called before it was ready, other `NetworkError`s.
    ///   After an error, `start` can be called again.
    func start() async throws(NetworkError) -> UInt16 {
        if let startTask {
            return try await startTask.value.get()
        }
        let generation = generation
        let task = Task { await self.open(generation) }
        startTask = task
        let result = await task.value
        if case .failure = result, startTask == task { startTask = nil }
        return try result.get()
    }

    /// Stops listening and closes the open connection, if any. Safe to call
    /// at any time.
    func stop() {
        generation += 1
        startTask = nil
        acceptTask?.cancel()
        acceptTask = nil
        connectionTask?.cancel()
        connectionTask = nil
        activeConnection?.close()
        activeConnection = nil
        connectedPeer = nil
        listener?.stop()
        listener = nil
        status = .stopped
    }

    // MARK: - Private

    private func open(_ generation: Int) async -> Result<UInt16, NetworkError> {
        // `stop` ran before this task did.
        guard generation == self.generation else { return .failure(.connectionClosed) }
        status = .starting
        let listener: TCPListener
        do throws(NetworkError) {
            listener = try TCPListener(port: port, localLinkOnly: localLinkOnly)
        } catch {
            status = .failed(error)
            return .failure(error)
        }
        self.listener = listener

        let bound: UInt16
        do throws(NetworkError) {
            bound = try await listener.start()
        } catch {
            // `stop` may have run while we waited: it already set the status.
            if generation == self.generation {
                self.listener = nil
                status = .failed(error)
            }
            return .failure(error)
        }
        guard generation == self.generation else {
            listener.stop()
            return .failure(.connectionClosed)
        }

        status = .listening(port: bound)
        Self.log.notice("Listening on port \(bound, privacy: .public)")
        acceptTask = Task { [weak self] in
            for await connection in listener.connections {
                self?.accept(connection)
            }
            self?.listenerEnded(listener)
        }
        return .success(bound)
    }

    /// The connection stream finished. If `stop` did not cause it, the
    /// listener failed: report it, and let `start` open a new one.
    private func listenerEnded(_ ended: TCPListener) {
        guard listener === ended else { return }
        let error = ended.failure ?? .connectionClosed
        Self.log.error("Listener ended: \(error.localizedDescription, privacy: .public)")
        stop()
        status = .failed(error)
    }

    private func accept(_ connection: TCPConnection) {
        guard activeConnection == nil else {
            Self.log.notice("Refused a second connection while one is open")
            connection.close()
            return
        }
        activeConnection = connection
        connectionTask = Task { [weak self] in
            await self?.serve(connection)
        }
    }

    private func serve(_ connection: TCPConnection) async {
        defer {
            connection.close()
            if activeConnection === connection {
                activeConnection = nil
                connectionTask = nil
                connectedPeer = nil
            }
        }
        do throws(NetworkError) {
            try await connection.start()
            connectedPeer = connection.remoteAddress
            Self.log.notice("Device connected from \(connection.remoteAddress)")
            while true {
                let message = try await connection.receive(timeout: idleTimeout)
                Self.logTestMessage(message)
                // Test exchange: echo the frame back. Replaced by the
                // pairing handshake.
                try await connection.send(message)
            }
        } catch {
            Self.log.notice("Connection from \(connection.remoteAddress) ended: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Logs a message of the test exchange. Debug builds log its text;
    /// release builds only its size. Remove with the echo: messages of the
    /// real protocol must never be logged.
    private static func logTestMessage(_ message: Data) {
        #if DEBUG
        log.notice("Test message (\(message.count, privacy: .public) bytes): \(loggable(message), privacy: .public)")
        #else
        log.notice("Received \(message.count, privacy: .public) bytes")
        #endif
    }

    /// `message` as one short log line. It is untrusted: control and other
    /// non-ASCII characters are escaped, so it cannot fake log lines, and
    /// bytes that are not UTF-8 are shown as hex.
    static func loggable(_ message: Data, limit: Int = 200) -> String {
        guard let text = String(data: message, encoding: .utf8) else {
            let hex = message.prefix(limit / 2).map { String(format: "%02x", $0) }.joined()
            return "0x" + hex + (message.count > limit / 2 ? "…" : "")
        }
        let scalars = text.unicodeScalars
        let line = scalars.prefix(limit).map { $0.escaped(asASCII: true) }.joined()
        return "\"" + line + "\"" + (scalars.count > limit ? "…" : "")
    }
}
