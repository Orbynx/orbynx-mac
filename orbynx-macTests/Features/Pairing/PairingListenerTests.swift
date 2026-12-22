import Foundation
import Testing
@testable import orbynx_mac

/// `PairingListener` over loopback, on any free port.
@Suite("PairingListener", .timeLimit(.minutes(1)))
struct PairingListenerTests {
    /// A listener that sends every message back, in place of the pairing protocol.
    private func makeListener(port: UInt16 = 0) -> PairingListener {
        PairingListener(port: port, localLinkOnly: false) { connection in
            try await connection.start()
            while true { try await connection.send(connection.receive(timeout: .seconds(30))) }
        }
    }

    /// A started client connected to `port`: the simulated Android app.
    private func connectClient(to port: UInt16) async throws -> TCPConnection {
        let client = try TCPConnection(host: "127.0.0.1", port: port)
        try await client.start()
        return client
    }

    /// Waits up to 2 s for `condition`.
    private func eventually(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func startListensAndReportsPort() async throws {
        let listener = makeListener()
        #expect(listener.status == .stopped)
        let port = try await listener.start()
        TestLog.log("listening on \(port)")
        #expect(port != 0)
        #expect(listener.status == .listening(port: port))
        listener.stop()
        #expect(listener.status == .stopped)
    }

    @Test func startIsIdempotent() async throws {
        let listener = makeListener()
        defer { listener.stop() }
        async let first = listener.start()
        async let second = listener.start()
        let (a, b) = try await (first, second)
        let third = try await listener.start()
        #expect(a == b)
        #expect(b == third)
    }

    @Test func connectedDeviceIsHandledAndShown() async throws {
        let listener = makeListener()
        defer { listener.stop() }
        let port = try await listener.start()

        let client = try await connectClient(to: port)
        defer { client.close() }
        #expect(try await eventually { listener.connectedPeer != nil })
        TestLog.log("connected peer = \(listener.connectedPeer ?? "-")")
        #expect(listener.connectedPeer?.hasPrefix("127.0.0.1:") == true)

        for text in ["hello from android", "second message"] {
            try await client.send(Data(text.utf8))
            let reply = try await client.receive(timeout: .seconds(5))
            TestLog.log("sent \"\(text)\", got \"\(String(decoding: reply, as: UTF8.self))\"")
            #expect(reply == Data(text.utf8))
        }
    }

    @Test func secondConnectionIsRefusedWhileOneIsOpen() async throws {
        let listener = makeListener()
        defer { listener.stop() }
        let port = try await listener.start()

        let first = try await connectClient(to: port)
        defer { first.close() }
        #expect(try await eventually { listener.connectedPeer != nil })

        let second = try TCPConnection(host: "127.0.0.1", port: port)
        defer { second.close() }
        try? await second.start() // the TCP handshake may finish before the close
        await #expect(throws: NetworkError.connectionClosed) {
            try await second.receive(timeout: .seconds(5))
        }

        // The first connection still works.
        try await first.send(Data("still here".utf8))
        #expect(try await first.receive(timeout: .seconds(5)) == Data("still here".utf8))
    }

    @Test func nextDeviceCanConnectAfterTheFirstLeaves() async throws {
        let listener = makeListener()
        defer { listener.stop() }
        let port = try await listener.start()

        let first = try await connectClient(to: port)
        #expect(try await eventually { listener.connectedPeer != nil })
        first.close()
        #expect(try await eventually { listener.connectedPeer == nil })

        let second = try await connectClient(to: port)
        defer { second.close() }
        try await second.send(Data("next".utf8))
        #expect(try await second.receive(timeout: .seconds(5)) == Data("next".utf8))
    }

    @Test func connectionIsClosedWhenTheHandlerIsDone() async throws {
        let listener = PairingListener(port: 0, localLinkOnly: false) { try await $0.start() }
        defer { listener.stop() }
        let client = try await connectClient(to: try await listener.start())
        defer { client.close() }
        await #expect(throws: NetworkError.connectionClosed) {
            try await client.receive(timeout: .seconds(5))
        }
        #expect(try await eventually { listener.connectedPeer == nil })
    }

    @Test func stopClosesTheOpenConnection() async throws {
        let listener = makeListener()
        let port = try await listener.start()
        let client = try await connectClient(to: port)
        defer { client.close() }
        #expect(try await eventually { listener.connectedPeer != nil })

        listener.stop()
        #expect(listener.status == .stopped)
        #expect(listener.connectedPeer == nil)
        await #expect(throws: NetworkError.connectionClosed) {
            try await client.receive(timeout: .seconds(5))
        }
        // Nothing listens on the port any more.
        let late = try TCPConnection(host: "127.0.0.1", port: port)
        await #expect(throws: NetworkError.connectionRefused) {
            try await late.start(timeout: .seconds(5))
        }
    }

    @Test func canStartAgainAfterStop() async throws {
        let listener = makeListener()
        _ = try await listener.start()
        listener.stop()
        let port = try await listener.start()
        defer { listener.stop() }
        #expect(listener.status == .listening(port: port))

        let client = try await connectClient(to: port)
        defer { client.close() }
        try await client.send(Data("again".utf8))
        #expect(try await client.receive(timeout: .seconds(5)) == Data("again".utf8))
    }

    @Test func stopWhileStartingAbandonsTheStart() async throws {
        // `.starting` is brief, and a busy machine can skip past it between two
        // looks. Try again with a new listener until `stop` lands inside it.
        for _ in 0..<50 {
            let listener = makeListener()
            let pending = Task { try await listener.start() }
            while listener.status == .stopped { await Task.yield() }
            guard listener.status == .starting else {
                _ = try await pending.value
                listener.stop()
                continue
            }
            listener.stop()
            await #expect(throws: NetworkError.connectionClosed) { try await pending.value }
            #expect(listener.status == .stopped)
            return
        }
        Issue.record("never saw the listener starting")
    }

    @Test func portInUseFailsAndCanBeRetried() async throws {
        let blocker = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await blocker.start()

        let listener = makeListener(port: port)
        await #expect(throws: NetworkError.addressInUse(port: port)) {
            try await listener.start()
        }
        #expect(listener.status == .failed(.addressInUse(port: port)))

        blocker.stop()
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await listener.start() == port)
        listener.stop()
    }
}
