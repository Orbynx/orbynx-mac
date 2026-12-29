import CoreGraphics
import Foundation
import Network
import Observation
import OrbynxNoise
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// The send box with simulated phones, over real encrypted connections.
@Suite("SendBox", .timeLimit(.minutes(1)))
final class SendBoxTests {
    @Observable final class Bonjour { var listed: [String: Set<NWEndpoint>] = [:] }

    private let folder = URL.temporaryDirectory.appending(path: "send-box-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let bonjour = Bonjour()
    private let store: TrustedDeviceStore
    private let connections: DeviceConnections
    private let box: SendBox
    private let running: Task<Void, Never>

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
        let identity = try OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
        let connections = DeviceConnections(
            store: store, thisMac: DeviceSessionTests.mac, retryDelay: .milliseconds(50), endpoints: { [bonjour] in bonjour.listed[$0.id] ?? [] }
        ) { publicKey, endpoint in
            try await .initiate(on: TCPConnection(to: endpoint), identity: identity, remotePublicKey: publicKey)
        }
        self.connections = connections
        box = SendBox(source: OfferSource(
            devices: { connections.devices }, session: { connections.canOffer($0) ? connections.openSessions[$0] : nil },
            offer: { await connections.offer($0, to: $1) }
        ))
        running = Task { await connections.run() }
    }

    isolated deinit {
        running.cancel()
        try? FileManager.default.removeItem(at: folder)
    }

    /// Collects what it is offered, like the Android app will.
    private final class Collector {
        let phone: FakePhone
        var offers: [FileOffer] = []
        /// By number.
        var content: [Int32: Data] = [:]
        var paths: [Int32: String] = [:]
        var requests: [FileDownloadRequest] = []
        /// How it ends an offer at once, without asking for a file.
        var refusal: OfferEnded.Reason?
        /// It loses the connection once, after so many bytes.
        var cutAfter: Int?
        private var done: Set<Int32> = []
        private var skipped: Int32 = 0
        private var request: Int32 = 0

        init(_ phone: FakePhone) {
            self.phone = phone
            phone.reports = [.offerReady(.init())]
            phone.answerOffer = { [unowned self] in answer($0) }
        }

        private func answer(_ message: PeerMessage.Content) -> [PeerMessage.Content] {
            switch message {
            case .offerFiles(let offer):
                if offers.last?.id != offer.id { (done, content) = ([], [:]) }
                offers.append(offer)
                if let refusal { return [.offerEnded(.init(id: offer.id, reason: refusal))] }
                return next()
            case .fileStart(let start): paths[requests.last!.offered.number] = start.path
            case .fileData(let part):
                content[requests.last!.offered.number, default: Data()] += part.content
                if let limit = cutAfter, content.values.reduce(0, { $0 + $1.count }) >= limit {
                    cutAfter = nil
                    phone.session?.close()
                }
            case .fileEnd, .downloadFailed:
                if case .downloadFailed = message { skipped += 1 }
                done.insert(requests.last!.offered.number)
                return next()
            default: break
            }
            return []
        }

        private func next() -> [PeerMessage.Content] {
            let offer = offers.last!
            guard let number = (1...offer.files).first(where: { !done.contains($0) }) else {
                return [.offerEnded(.init(id: offer.id, reason: .complete, skipped: skipped))]
            }
            request += 1
            let new = FileDownloadRequest(id: request, offer: offer.id, number: number, offset: Int64(content[number]?.count ?? 0))
            requests.append(new)
            return [.downloadFile(new)]
        }
    }

    private func linkedPhone(_ id: String = "phone-1") async throws -> FakePhone {
        let phone = try await FakePhone(id: id)
        try phone.link(in: store)
        bonjour.listed[id] = [phone.endpoint]
        return phone
    }

    @discardableResult
    private func write(_ path: String, _ size: Int) throws -> (url: URL, content: Data) {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let content = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 9) })
        try content.write(to: url)
        return (url, content)
    }

    private func isReady(_ id: String = "phone-1") -> Bool {
        connections.devices.first { $0.id == id }.map { box.readiness(of: $0) == .ready } ?? false
    }

    // MARK: - Collecting

    @Test func collectsFilesOnceAndForgetsThem() async throws {
        let (a, b) = (try write("a.txt", 5).url, try write("b.txt", 7).url)
        await box.add([a, b, a, folder.appending(path: "gone.txt")])
        await box.add([b])
        #expect(box.files.map(\.name) == ["a.txt", "b.txt"] && box.size == 12)
        #expect(!box.canSend, "no device")
        box.send()
        #expect(box.sendings.isEmpty && box.files.count == 2)
        box.remove(box.files[0].id)
        #expect(box.files.map(\.name) == ["b.txt"])
        box.clear()
        #expect(box.files.isEmpty)
    }

    /// It would end the session.
    @Test func aPhoneWithAnOlderAppIsNeverAsked() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        try await eventually("connected") { connections.openSessions["phone-1"] != nil && phone.subscriptions == 1 }
        await box.add([try write("a.txt", 5).url])
        #expect(try box.readiness(of: #require(box.device)) == .outdated && !box.canSend)
        box.send()
        #expect(box.sendings.isEmpty)
        #expect(await connections.offer(.init(offer: .init(id: 1, files: 1, size: 1, title: "a")) { _, _ in }, to: "phone-1") == .offline)
    }

    @Test func theUserPicksTheDevice() async throws {
        let (first, second) = (try await linkedPhone("phone-1"), try await linkedPhone("phone-2"))
        defer { first.stop(); second.stop() }
        let collector = Collector(second)
        try await eventually("ready") { isReady("phone-2") && connections.openSessions["phone-1"] != nil }
        #expect(box.device?.id == "phone-2", "the one that is ready")
        box.pick("phone-1")
        #expect(box.device?.id == "phone-1" && !box.canSend)
        box.pick("phone-2")
        await box.add([try write("a.txt", 5).url])
        box.send()
        try await eventually("sent") { box.sendings.first?.state == .finished(skipped: 0) }
        #expect(collector.offers.count == 1 && !first.received.contains { if case .offerFiles = $0 { true } else { false } })
    }

    // MARK: - Sending

    @Test func thePhoneGetsEveryFile() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        let collector = Collector(phone)
        try await eventually("ready") { isReady() }
        let (photo, empty, clip) = (try write("photo.jpg", 200_000), try write("Trip/empty.txt", 0), try write("Trip/z/clip.mp4", 70_000))
        await box.add([photo.url, folder.appending(path: "Trip")])
        box.send()
        #expect(box.files.isEmpty && box.sendings.count == 1, "the box is free for the next ones")
        let sending = box.sendings[0]
        try await eventually("sent") { sending.state == .finished(skipped: 0) }
        #expect(sending.sent == 270_000 && sending.total == 270_000 && sending.filesDone == 3 && sending.fileCount == 3 && sending.progress == 1)
        #expect(collector.paths == [1: "photo.jpg", 2: "Trip/empty.txt", 3: "Trip/z/clip.mp4"])
        #expect(collector.content[1] == photo.content && collector.content[2] ?? Data() == empty.content && collector.content[3] == clip.content)
        #expect(collector.offers.map(\.title) == ["photo.jpg"] && collector.offers[0].size == 270_000)
        box.removeFinished()
        #expect(box.sendings.isEmpty)
    }

    @Test func goesOnWhereItWasAfterALostConnection() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        let collector = Collector(phone)
        collector.cutAfter = 900_000
        try await eventually("ready") { isReady() }
        let movie = try write("movie.mp4", 3_000_000)
        await box.add([movie.url])
        box.send()
        try await eventually("sent") { box.sendings[0].state == .finished(skipped: 0) }
        #expect(phone.handshakes == 2)
        #expect(collector.offers.count == 2 && collector.offers[0] == collector.offers[1], "the same offer, so nobody is asked again")
        #expect(collector.requests.count == 2 && collector.requests[1].offset >= 900_000)
        #expect(collector.content[1] == movie.content && box.sendings[0].sent == 3_000_000)
    }

    @Test(arguments: [(OfferedEnd.declined, Sending.State.declined), (.stopped, .stopped), (.noSpace, .failed(.noSpace)), (.failed, .failed(.phone))])
    func saysWhyThePhoneDidNotTakeThem(end: OfferedEnd, state: Sending.State) async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        let collector = Collector(phone)
        collector.refusal = end.reason
        var problems = 0
        box.onProblem = { problems += 1 }
        try await eventually("ready") { isReady() }
        await box.add([try write("a.txt", 5).url])
        box.send()
        try await eventually("over") { box.sendings[0].state == state && problems == 1 }

        // The user tries again.
        collector.refusal = nil
        box.retry(box.sendings[0].id)
        try await eventually("sent") { box.sendings.count == 1 && box.sendings[0].state == .finished(skipped: 0) }
        #expect(collector.offers.count == 2 && collector.offers[0].id != collector.offers[1].id, "a new offer")
    }

    /// The type of the messages isn't sendable to a test's arguments.
    enum OfferedEnd: Sendable {
        case declined, stopped, noSpace, failed
        var reason: OfferEnded.Reason {
            switch self {
            case .declined: .declined
            case .stopped: .stopped
            case .noSpace: .noSpace
            case .failed: .failed
            }
        }
    }

    @Test func aPhoneTakesOneOfferAtATime() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        phone.reports = [.offerReady(.init())]
        var offers: [FileOffer] = []
        phone.answerOffer = { if case .offerFiles(let offer) = $0 { offers.append(offer) }; return [] }
        try await eventually("ready") { isReady() }
        for name in ["a.txt", "b.txt"] {
            await box.add([try write(name, 5).url])
            box.send()
        }
        try await eventually("offered") { offers.count == 1 && box.sendings.map(\.state) == [.offered, .waiting] }
        try await Task.sleep(for: .milliseconds(100))
        #expect(offers.map(\.title) == ["a.txt"])
        // Stopping the first one is the turn of the next.
        box.dismiss(box.sendings[0].id)
        try await eventually("the next") { offers.map(\.title) == ["a.txt", "b.txt"] }
        #expect(phone.received.contains(.withdrawOffer(.init(id: offers[0].id))))
        #expect(connections.openSessions["phone-1"] != nil)
    }

    /// An app that ends the session whenever it is asked.
    @Test func givesUpWhenTheConnectionAlwaysEnds() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        phone.reports = [.offerReady(.init())]
        phone.answerOffer = { [unowned phone] in
            if case .offerFiles = $0 { phone.session?.close() }
            return []
        }
        try await eventually("ready") { isReady() }
        await box.add([try write("a.txt", 5).url])
        box.send()
        try await eventually("given up") { box.sendings[0].state == .failed(.connection) }
    }

    @Test func filesThatAreGoneAreLeftOut() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        let collector = Collector(phone)
        try await eventually("ready") { isReady() }
        let (gone, kept) = (try write("gone.txt", 5), try write("kept.txt", 6))
        await box.add([gone.url, kept.url])
        try FileManager.default.removeItem(at: gone.url)
        box.send()
        try await eventually("sent") { box.sendings[0].state == .finished(skipped: 1) }
        #expect(collector.content == [2: kept.content])
    }

    @Test func forgetsTheFilesForADeviceThatIsRemoved() async throws {
        let phone = try await linkedPhone()
        defer { phone.stop() }
        phone.reports = [.offerReady(.init())]
        try await eventually("ready") { isReady() }
        await box.add([try write("a.txt", 5).url])
        box.send()
        try await eventually("offered") { box.sendings[0].state == .offered }
        box.forget("phone-1")
        #expect(box.sendings.isEmpty)
    }

    // MARK: - The window

    @Test func theBoxOpensUnderTheIconAndStaysOnTheScreen() {
        let visible = CGRect(x: 0, y: 0, width: 1470, height: 919)
        let size = SendBoxPanel.size
        let middle = SendBoxPanel.frame(under: CGRect(x: 900, y: 925, width: 30, height: 24), in: visible)
        #expect(middle.midX == 915 && middle.maxY == 919)
        #expect(SendBoxPanel.frame(under: CGRect(x: 1440, y: 925, width: 30, height: 24), in: visible).maxX == 1470)
        #expect(SendBoxPanel.frame(under: nil, in: visible) == CGRect(x: 1470 - size.width, y: 919 - size.height, width: size.width, height: size.height))
    }
}
