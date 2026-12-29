import Foundation
import Network
import OrbynxNoise
import OrbynxProtocol
@testable import orbynx_mac

/// A phone that announces a port and answers Macs like the Android app does,
/// with the real Noise library over loopback TCP.
final class FakePhone {
    let id: String
    var name: String
    let identity = try! OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
    private let listener: TCPListener
    private(set) var endpoint: NWEndpoint!

    /// Whether this phone still trusts the Mac.
    var isLinked = true
    /// Replaces its first answer.
    var answer: PeerMessage.Content?
    /// It holds each Mac's `hello` back until this is false.
    var isSlow = false
    var answersPings = true
    /// What it answers to a subscription.
    var reports: [PeerMessage.Content] = []
    /// What it answers when it is asked for a folder.
    var answerFiles: (FileListRequest) -> [PeerMessage.Content] = { _ in [] }

    /// What it answers to a command for its notifications, or when it is asked for a picture.
    var answerNotifications: (PeerMessage.Content) -> [PeerMessage.Content] = { _ in [] }

    /// What it answers when it is asked for albums, photos or a thumbnail.
    var answerPhotos: (PeerMessage.Content) -> [PeerMessage.Content] = { _ in [] }

    /// What it answers when it is asked for conversations, texts or contacts, or to send a text.
    var answerTexts: (PeerMessage.Content) -> [PeerMessage.Content] = { _ in [] }

    /// What it answers when it is asked for its history of calls, or to do something with one.
    var answerCalls: (PeerMessage.Content) -> [PeerMessage.Content] = { _ in [] }

    /// What it answers when it is asked for a file.
    var answerDownload: (FileDownloadRequest) -> [PeerMessage.Content] = { _ in [] }

    /// What it answers when it is asked for its screen, and after each frame that the Mac got.
    var answerMirror: (PeerMessage.Content) -> [PeerMessage.Content] = { _ in [] }

    /// What it answers to an offer of files, to every part of one, and to the end of its own.
    var answerOffer: (PeerMessage.Content) -> [PeerMessage.Content] = { _ in [] }

    private(set) var handshakes = 0
    /// Every message after the handshake, from all channels.
    private(set) var received: [PeerMessage.Content] = []
    /// Like the real phone, it keeps only the newest.
    private(set) var session: SecureChannel?

    init(id: String = "phone-1", name: String = "Pixel 9") async throws {
        self.id = id
        self.name = name
        listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        endpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        Task { [weak self, listener] in
            for await connection in listener.connections {
                Task { try? await self?.serve(connection) }
            }
        }
    }

    var details: DeviceDescription { .init(id: id, name: name, model: "Google Pixel 9", os: "Android 17", kind: .phone) }
    var pings: Int { received.count { $0 == .ping(.init()) } }
    var greetings: Int { received.count { if case .hello = $0 { true } else { false } } }
    var subscriptions: Int { received.count { $0 == .subscribe(.init(topics: [.battery, .screenTime, .notifications, .texts, .mirroring, .control, .calls, .clipboard, .computer, .offers, .phoneOffers])) } }

    /// Links it with a Mac.
    @discardableResult
    func link(in store: TrustedDeviceStore, name: String = "Pixel 9") throws -> LinkedDevice {
        try store.addTrustedDevice(
            id: id, details: .init(name: name, model: "Google Pixel 9", operatingSystem: "Android 17", kind: .phone),
            publicKey: identity.publicKey()
        )
    }

    func stop() {
        listener.stop()
        session?.close()
    }

    private func serve(_ connection: TCPConnection) async throws {
        let channel = try await SecureChannel.respond(on: connection, identity: identity)
        defer {
            channel.close()
            if session === channel { session = nil }
        }
        handshakes += 1
        received.append(try await channel.receive(timeout: .seconds(5)))
        while isSlow { try await Task.sleep(for: .milliseconds(5)) }
        guard isLinked else { return try await channel.send(.notLinked(.init())) }
        session?.close()
        session = channel
        try await channel.send(answer ?? .hello(details))
        while true {
            let message = try await channel.receive(timeout: .seconds(30))
            received.append(message)
            if message == .notLinked(.init()) { return }
            if message == .ping(.init()), answersPings { try await channel.send(.pong(.init())) }
            if case .subscribe = message { for report in reports { try await channel.send(report) } }
            if case .downloadFile(let request) = message { for answer in answerDownload(request) { try await channel.send(answer) } }
            switch message {
            case .dismissNotifications, .pressNotification, .snoozeNotification, .loadImage:
                for answer in answerNotifications(message) { try await channel.send(answer) }
            case .listAlbums, .listPhotos, .loadThumbnail:
                for answer in answerPhotos(message) { try await channel.send(answer) }
            case .listConversations, .listTexts, .listContacts, .sendText:
                for answer in answerTexts(message) { try await channel.send(answer) }
            case .listCalls, .placeCall, .controlCall, .changeCallAudio:
                for answer in answerCalls(message) { try await channel.send(answer) }
            case .startMirror, .mirrorFrameReceived:
                for answer in answerMirror(message) { try await channel.send(answer) }
            case .offerFiles, .withdrawOffer, .fileStart, .fileData, .fileEnd, .downloadFailed, .offerEnded:
                for answer in answerOffer(message) { try await channel.send(answer) }
            default: break
            }
            if case .listFiles(let request) = message { for answer in answerFiles(request) { try await channel.send(answer) } }
        }
    }
}
