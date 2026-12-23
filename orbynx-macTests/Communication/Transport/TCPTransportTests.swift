import Foundation
import Network
import Testing
@testable import orbynx_mac

/// `TCPListener` and `TCPConnection` over loopback. The listener binds any
/// free port, and local-link filtering is off so loopback peers are accepted.
@Suite("TCPTransport", .timeLimit(.minutes(1)))
struct TCPTransportTests {
    /// A started listener, and the first connection it accepted from a
    /// started client, both ready.
    private func connectedPair() async throws -> (listener: TCPListener, server: TCPConnection, client: TCPConnection) {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        let client = try TCPConnection(host: "127.0.0.1", port: port)
        try await client.start()
        var iterator = listener.connections.makeAsyncIterator()
        let server = try #require(await iterator.next())
        try await server.start()
        return (listener, server, client)
    }

    @Test func listenerReportsBoundPort() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        TestLog.log("bound port = \(port)")
        #expect(port != 0)
        listener.stop()
    }

    @Test func messagesRoundTripInBothDirections() async throws {
        let (listener, server, client) = try await connectedPair()
        defer { listener.stop(); server.close(); client.close() }

        try await client.send(Data("ping from android".utf8))
        let received = try await server.receive(timeout: .seconds(5))
        TestLog.log("server received \(received.count) bytes from \(server.remoteAddress)")
        #expect(received == Data("ping from android".utf8))

        try await server.send(Data("pong from mac".utf8))
        #expect(try await client.receive(timeout: .seconds(5)) == Data("pong from mac".utf8))
    }

    @Test func framesKeepTheirBoundaries() async throws {
        let (listener, server, client) = try await connectedPair()
        defer { listener.stop(); server.close(); client.close() }

        let messages = [Data("a".utf8), Data(repeating: 7, count: 65_535), Data("last".utf8)]
        for message in messages { try await client.send(message) }
        for message in messages {
            #expect(try await server.receive(timeout: .seconds(5)) == message)
        }
    }

    @Test func remoteAddressIsHostAndPort() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        defer { listener.stop() }
        let client = try TCPConnection(host: "127.0.0.1", port: port)
        defer { client.close() }
        try await client.start()
        var iterator = listener.connections.makeAsyncIterator()
        let server = try #require(await iterator.next())
        defer { server.close() }

        TestLog.log("server sees \(server.remoteAddress), client sees \(client.remoteAddress)")
        #expect(client.remoteAddress == "127.0.0.1:\(port)")
        #expect(server.remoteAddress.hasPrefix("127.0.0.1:"))
    }

    @Test func receiveTimesOutAndClosesTheConnection() async throws {
        let (listener, server, client) = try await connectedPair()
        defer { listener.stop(); server.close(); client.close() }

        await #expect(throws: NetworkError.timedOut) {
            try await server.receive(timeout: .milliseconds(200))
        }
        // The timeout closed the server side; the client sees the close.
        await #expect(throws: NetworkError.connectionClosed) {
            try await client.receive(timeout: .seconds(5))
        }
    }

    @Test func peerCloseEndsReceive() async throws {
        let (listener, server, client) = try await connectedPair()
        defer { listener.stop(); server.close() }

        client.close()
        await #expect(throws: NetworkError.connectionClosed) {
            try await server.receive(timeout: .seconds(5))
        }
    }

    @Test func closeInTheMiddleOfAFrameIsReported() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        defer { listener.stop() }
        let raw = try await RawClient.connect(port: port)
        var iterator = listener.connections.makeAsyncIterator()
        let server = try #require(await iterator.next())
        try await server.start()
        defer { server.close() }

        // Announces 10 bytes, sends 3, then closes.
        try await raw.send(Data([0x00, 0x0A, 1, 2, 3]))
        raw.close()
        await #expect(throws: NetworkError.connectionClosed) {
            try await server.receive(timeout: .seconds(5))
        }
    }

    @Test func emptyFrameHeaderIsRejectedAndCloses() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        defer { listener.stop() }
        let raw = try await RawClient.connect(port: port)
        defer { raw.close() }
        var iterator = listener.connections.makeAsyncIterator()
        let server = try #require(await iterator.next())
        try await server.start()

        try await raw.send(Data([0x00, 0x00, 0x41]))
        await #expect(throws: NetworkError.emptyFrame) {
            try await server.receive(timeout: .seconds(5))
        }
        // The stream cannot be trusted after a bad header: it is closed.
        await #expect(throws: NetworkError.connectionClosed) {
            try await server.receive(timeout: .seconds(5))
        }
    }

    @Test func sendRejectsInvalidPayloads() async throws {
        let (listener, server, client) = try await connectedPair()
        defer { listener.stop(); server.close(); client.close() }

        await #expect(throws: NetworkError.emptyFrame) { try await client.send(Data()) }
        await #expect(throws: NetworkError.frameTooLarge(65_536)) { try await client.send(Data(count: 65_536)) }
        // Nothing was sent, so the connection is still usable.
        try await client.send(Data("ok".utf8))
        #expect(try await server.receive(timeout: .seconds(5)) == Data("ok".utf8))
    }

    @Test func secondListenerOnSamePortReportsAddressInUse() async throws {
        let first = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await first.start()
        defer { first.stop() }

        let second = try TCPListener(port: port, localLinkOnly: false)
        await #expect(throws: NetworkError.addressInUse(port: port)) {
            try await second.start()
        }
    }

    @Test func connectingToAClosedPortFails() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        listener.stop()
        try await Task.sleep(for: .milliseconds(100))

        let client = try TCPConnection(host: "127.0.0.1", port: port)
        await #expect(throws: NetworkError.connectionRefused) {
            try await client.start(timeout: .seconds(5))
        }
    }

    @Test func stopFinishesTheConnectionStream() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        _ = try await listener.start()
        listener.stop()
        var iterator = listener.connections.makeAsyncIterator()
        #expect(await iterator.next() == nil)
        #expect(listener.failure == nil)
    }

    @Test func stopBeforeReadyFailsStart() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        listener.stop()
        await #expect(throws: NetworkError.connectionClosed) {
            try await listener.start()
        }
    }

    @Test func cancellingAReceiveClosesTheConnection() async throws {
        let (listener, server, client) = try await connectedPair()
        defer { listener.stop(); client.close() }

        let pending = Task { try await server.receive(timeout: .seconds(30)) }
        try await Task.sleep(for: .milliseconds(100))
        pending.cancel()
        await #expect(throws: NetworkError.connectionClosed) { try await pending.value }
    }
}

/// A client that writes raw bytes, to send frames `TCPConnection` would refuse.
nonisolated struct RawClient: Sendable {
    let connection: NWConnection

    static func connect(port: UInt16) async throws -> RawClient {
        let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let queue = DispatchQueue(label: "raw-client")
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<Result<Void, NWError>, Never>) in
            let once = OneShotContinuation(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.resume(.success(()))
                case .failed(let error), .waiting(let error): once.resume(.failure(error))
                default: break
                }
            }
            connection.start(queue: queue)
        }
        try result.get()
        return RawClient(connection: connection)
    }

    func send(_ bytes: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(content: bytes, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    func close() { connection.cancel() }
}
