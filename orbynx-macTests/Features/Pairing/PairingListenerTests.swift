import CoreImage
import Foundation
import SwiftUI
import Testing
@testable import orbynx_mac

/// `PairingListener` over loopback, on any free port.
@Suite("PairingListener", .timeLimit(.minutes(1)))
struct PairingListenerTests {
    private func makeListener(idleTimeout: Duration = .seconds(30)) -> PairingListener {
        PairingListener(port: 0, localLinkOnly: false, idleTimeout: idleTimeout)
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

    @Test func androidTestMessageIsEchoed() async throws {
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

    @Test func idleConnectionIsClosed() async throws {
        let listener = makeListener(idleTimeout: .milliseconds(300))
        defer { listener.stop() }
        let port = try await listener.start()

        let client = try await connectClient(to: port)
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
        let listener = makeListener()
        let pending = Task { try await listener.start() }
        // Stop once the listener is binding, before it is ready. Polling by
        // yielding, not sleeping, sees `.starting` before the ready callback
        // gets back to the main actor; `stop` then runs in the same main-actor
        // turn, so the listener cannot become ready in between.
        var yields = 0
        while listener.status != .starting, yields < 10_000 {
            await Task.yield()
            yields += 1
        }
        try #require(listener.status == .starting)
        listener.stop()
        await #expect(throws: NetworkError.connectionClosed) { try await pending.value }
        #expect(listener.status == .stopped)
    }

    @Test func portInUseFailsAndCanBeRetried() async throws {
        let blocker = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await blocker.start()

        let listener = PairingListener(port: port, localLinkOnly: false)
        await #expect(throws: NetworkError.addressInUse(port: port)) {
            try await listener.start()
        }
        #expect(listener.status == .failed(.addressInUse(port: port)))

        blocker.stop()
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await listener.start() == port)
        listener.stop()
    }

    // MARK: - Test message logging

    @Test func loggableShowsText() {
        #expect(PairingListener.loggable(Data("hello from android".utf8)) == "\"hello from android\"")
    }

    @Test func loggableEscapesControlCharacters() {
        let line = PairingListener.loggable(Data("a\nfake line\u{1B}[31m".utf8))
        TestLog.log(line)
        #expect(!line.contains("\n"))
        #expect(!line.contains("\u{1B}"))
    }

    @Test func loggableShowsInvalidUTF8AsHexAndTruncates() {
        #expect(PairingListener.loggable(Data([0xFF, 0x00])) == "0xff00")
        #expect(PairingListener.loggable(Data("abcdef".utf8), limit: 3) == "\"abc\"…")
        #expect(PairingListener.loggable(Data([0xFF, 0xFE, 0xFD]), limit: 4) == "0xfffe…")
    }

    // MARK: - From QR code to test message

    /// The phone's side of the flow: scan the QR code as it is drawn on
    /// screen, connect to the endpoint in it, and exchange test messages.
    @Test func scannedQRCodeLeadsToATestExchange() async throws {
        let listener = makeListener()
        defer { listener.stop() }
        let port = try await listener.start()
        let service = PairingService(
            deviceStore: try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
        )
        defer { service.cancelPairing() }
        let host = LocalNetworkAddress.primaryIPv4() ?? "127.0.0.1"
        let session = try service.startPairing(endpoint: PairingEndpoint(host: host, port: port))

        let matrix = try QRCodeMatrix(content: PairingPayload(session: session).encoded())
        let renderer = ImageRenderer(content: QRCodeView(matrix: matrix).frame(width: 320, height: 320))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        let code = detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
        let scanned = try PairingPayload.decode(#require(code))
        TestLog.log("scanned \(scanned.endpoint.host):\(scanned.endpoint.port)")
        #expect(scanned.sessionId == session.sessionId)

        let phone = try TCPConnection(host: scanned.endpoint.host, port: scanned.endpoint.port)
        defer { phone.close() }
        try await phone.start()
        for text in ["hello from android", "test message 2"] {
            try await phone.send(Data(text.utf8))
            #expect(try await phone.receive(timeout: .seconds(5)) == Data(text.utf8))
        }
        // The test exchange does not pair or trust anything.
        #expect(service.currentSession?.state == .waitingForDevice)
    }
}
