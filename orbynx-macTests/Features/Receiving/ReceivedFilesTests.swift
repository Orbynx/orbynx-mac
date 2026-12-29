import Foundation
import OrbynxNoise
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// The test plays the phone: it decides what arrives, and when.
@Suite("ReceivedFiles", .serialized, .timeLimit(.minutes(1)))
final class ReceivedFilesTests {
    private struct Request: Equatable {
        let number: Int32
        let offset: Int64
    }

    private let folder = URL.temporaryDirectory.appending(path: "received-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let suite = "ReceivedFilesTests-\(UUID().uuidString)"
    private let location: DownloadLocation
    private let device = LinkedDevice(
        id: "phone", name: "Pixel", model: "Google Pixel", platform: "Android 17", kind: .phone, fingerprint: "ab",
        pairedAt: .now, lastConnectedAt: nil, status: .connected
    )

    private var files: [(path: String, content: Data)] = []
    private var modified: Int64 = 1_700_000_000
    /// Files stop after this many bytes, until it is `nil`.
    private var limit: Int?
    private var isConnected = true
    private var failures: [Int32: FileTransferError] = [:]
    private var requests: [Request] = []
    private var ends: [OfferEnded] = []
    private var ended: [IncomingFiles] = []
    private var revealed: [URL] = []
    private var space: Int64? = 1_000_000

    private func makeReceived(patience: Duration = .seconds(30)) -> ReceivedFiles {
        let received = ReceivedFiles(
            location: location, patience: patience, freeSpace: { [unowned self] _ in space }, showInFinder: { [unowned self] in revealed = $0 }
        )
        received.use(IncomingSource(
            fetch: { [unowned self] _, _, number, offset, receiver throws(FileTransferError) in try await send(number, offset, receiver) },
            end: { [unowned self] _, end in if isConnected { ends.append(end) } }
        ))
        received.onEnd = { [unowned self] in ended.append($0) }
        return received
    }

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        location = DownloadLocation(defaults: UserDefaults(suiteName: suite)!)
        try location.choose(folder)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func send(_ number: Int32, _ offset: Int64, _ receiver: any FileReceiver) async throws(FileTransferError) {
        requests.append(.init(number: number, offset: offset))
        guard isConnected else { throw .offline }
        if let failure = failures[number] { throw failure }
        let file = files[Int(number) - 1]
        var start = FileStart(id: 1, size: Int64(file.content.count), modified: modified)
        start.path = file.path
        try receiver.start(start)
        var position = Int(offset)
        while position < file.content.count {
            if Task.isCancelled { throw .cancelled }
            if !isConnected { throw .disconnected }
            if let limit, position >= limit {
                try? await Task.sleep(for: .milliseconds(2))
                continue
            }
            let end = min(file.content.count, position + 10, limit ?? .max)
            try receiver.write(file.content[position..<end])
            position = end
        }
    }

    private func offer(_ id: Int64 = 7) -> FileOffer {
        FileOffer(id: id, files: files.count, size: files.reduce(0) { $0 + Int64($1.content.count) }, title: files[0].path)
    }

    private func bytes(_ count: Int = 100) -> Data { Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }
    private func content(_ path: String) -> Data? { try? Data(contentsOf: folder.appending(path: path)) }
    /// Everything in the folder, also what isn't complete.
    private var names: [String] { FileManager.default.subpaths(atPath: folder.path(percentEncoded: false))!.sorted() }

    @Test func savesEveryFileWithoutAQuestion() async throws {
        files = [("a.jpg", bytes()), ("Trip/b.jpg", bytes(35)), ("empty", Data())]
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("arrived") { ended.count == 1 }
        #expect(received.groups[0].state == .finished(skipped: 0))
        #expect(ends == [.init(id: 7, reason: .complete)])
        #expect(content("a.jpg") == files[0].content && content("Trip/b.jpg") == files[1].content)
        #expect(names == ["Trip", "Trip/b.jpg", "a.jpg", "empty"])
        let attributes = try FileManager.default.attributesOfItem(atPath: folder.appending(path: "a.jpg").path(percentEncoded: false))
        #expect(attributes[.modificationDate] as? Date == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(received.groups[0].headline == "Received a.jpg and 2 more")
        #expect(received.reveal(received.groups[0]) && revealed.count == 3)
        received.removeFinished()
        #expect(received.groups.isEmpty)
    }

    @Test func namesNeverLeaveTheFolderOrReplaceAFile() async throws {
        try bytes(3).write(to: folder.appending(path: "a"))
        files = [("a", bytes()), ("../../b", bytes()), ("/c", bytes()), (".hidden", bytes()), ("A", bytes())]
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("arrived") { ended.count == 1 }
        #expect(ended[0].state == .finished(skipped: 0))
        #expect(content("a")?.count == 3)
        #expect(ended[0].saved.count == 5)
        #expect(ended[0].saved.allSatisfy { $0.url.standardizedFileURL.path().hasPrefix(folder.standardizedFileURL.path()) })
        #expect(names.filter { !$0.contains("/") }.allSatisfy { !$0.hasPrefix(".") })
    }

    @Test func goesOnWhereItWasAfterALostConnection() async throws {
        files = [("a.jpg", bytes())]
        limit = 40
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("a part") { received.groups[0].received == 40 }
        isConnected = false
        try await eventually("waits") { received.groups[0].state == .waiting }
        #expect(received.progress == nil && ended.isEmpty)
        (isConnected, limit) = (true, nil)
        received.offered(offer(), by: device)
        try await eventually("arrived") { ended.count == 1 }
        #expect(requests == [.init(number: 1, offset: 0), .init(number: 1, offset: 40)])
        #expect(content("a.jpg") == files[0].content)
        #expect(received.groups.count == 1)
    }

    @Test func startsOverIfTheFileChangedMeanwhile() async throws {
        files = [("a.jpg", bytes())]
        limit = 40
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("a part") { received.groups[0].received == 40 }
        isConnected = false
        try await eventually("waits") { received.groups[0].state == .waiting }
        files = [("a.jpg", bytes())]
        (isConnected, limit, modified) = (true, nil, 1_700_000_005)
        received.offered(offer(), by: device)
        try await eventually("arrived") { ended.count == 1 }
        #expect(requests.map(\.offset) == [0, 40, 0])
        #expect(content("a.jpg") == files[0].content && names == ["a.jpg"])
    }

    @Test func repeatsItsAnswerIfThePhoneOffersThemAgain() async throws {
        files = [("a.jpg", bytes())]
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("arrived") { ended.count == 1 }
        received.removeFinished()
        received.offered(offer(), by: device)
        #expect(ends == [.init(id: 7, reason: .complete), .init(id: 7, reason: .complete)])
        #expect(requests.count == 1 && received.groups.isEmpty)
    }

    @Test func leavesOutWhatThePhoneCannotRead() async throws {
        files = [("a.jpg", bytes()), ("b.jpg", bytes())]
        failures = [2: .unreadable]
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("over") { ended.count == 1 }
        #expect(ended[0].state == .finished(skipped: 1) && ends == [.init(id: 7, reason: .complete, skipped: 1)])
        failures = [1: .notFound, 2: .unreadable]
        received.offered(offer(8), by: device)
        try await eventually("over") { ended.count == 2 }
        #expect(ended[1].state == .failed(.unreadable) && names == ["a.jpg"])
    }

    @Test func stoppingKeepsOnlyWhatIsComplete() async throws {
        files = [("a.jpg", bytes(30)), ("b.jpg", bytes())]
        limit = 40
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("a file and a part") { received.groups[0].received == 70 && received.groups[0].filesDone == 1 }
        received.remove(received.groups[0])
        #expect(received.groups.isEmpty && ends == [.init(id: 7, reason: .stopped)])
        try await eventually("the part is gone") { names == ["a.jpg"] }
        #expect(ended.isEmpty, "the user knows")
    }

    @Test func thePhoneCanTakeThemBackOrOfferOthers() async throws {
        files = [("a.jpg", bytes())]
        limit = 40
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("a part") { received.groups[0].received == 40 }
        received.withdrawn(6, by: "phone")
        #expect(received.groups[0].state == .loading)
        received.withdrawn(7, by: "phone")
        #expect(received.groups[0].state == .failed(.withdrawn))
        received.offered(offer(8), by: device)
        try await eventually("a part") { received.groups[1].received == 40 }
        limit = nil
        received.offered(offer(9), by: device)
        #expect(received.groups[1].state == .failed(.withdrawn))
        try await eventually("arrived") { received.groups[2].state == .finished(skipped: 0) }
        #expect(ends == [.init(id: 9, reason: .complete)])
        try await eventually("nothing unfinished") { names == ["a.jpg"] }
    }

    @Test func aFullDiskEndsItBeforeItStarts() async throws {
        files = [("a.jpg", bytes())]
        space = 99
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("over") { ended.count == 1 }
        #expect(ended[0].state == .failed(.noSpace) && ends == [.init(id: 7, reason: .noSpace)] && requests.isEmpty)
    }

    @Test func aPhoneThatSendsNothingIsGivenUp() async throws {
        files = [("a.jpg", bytes())]
        limit = 40
        let received = makeReceived(patience: .milliseconds(400))
        received.offered(offer(), by: device)
        try await eventually("over") { ended.count == 1 }
        #expect(ended[0].state == .failed(.timedOut) && ends == [.init(id: 7, reason: .failed)])
        #expect(names.isEmpty)
    }

    @Test func nothingUnfinishedStaysAfterQuittingOrRemovingTheDevice() async throws {
        files = [("a.jpg", bytes())]
        limit = 40
        let received = makeReceived()
        received.offered(offer(), by: device)
        try await eventually("a part") { received.groups[0].received == 40 }
        received.discardUnfinished()
        #expect(names.isEmpty)
        received.forget("phone")
        #expect(received.groups.isEmpty)
    }

    // MARK: - With a session

    @Test func collectsFilesFromAConnectedPhone() async throws {
        let store = try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
        let phone = try await FakePhone()
        defer { phone.stop() }
        try phone.link(in: store)
        let photo = bytes(200)
        phone.reports = [.offerFiles(.init(id: 7, files: 1, size: 200, title: "a.jpg"))]
        phone.answerDownload = { request in
            #expect(request.offered.offer == 7 && request.offered.number == 1 && request.path.isEmpty)
            var start = FileStart(id: request.id, size: 200, modified: 5)
            start.path = "a.jpg"
            return [.fileStart(start), .fileData(.init(id: request.id, content: photo)), .fileEnd(.init(id: request.id))]
        }
        let identity = try OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
        let connections = DeviceConnections(
            store: store, thisMac: DeviceSessionTests.mac, retryDelay: .milliseconds(20), endpoints: { _ in [phone.endpoint] }
        ) { key, endpoint in
            try await .initiate(on: TCPConnection(to: endpoint), identity: identity, remotePublicKey: key)
        }
        let received = makeReceived()
        received.use(IncomingSource(
            fetch: { id, offer, number, offset, receiver throws(FileTransferError) in
                try await connections.collect(number, of: offer, from: offset, on: id, to: receiver)
            },
            end: { id, end in connections.end(end, on: id) }
        ))
        connections.onOffer = { id, offer in received.offered(offer, by: connections.devices.first { $0.id == id }!) }
        let running = Task { await connections.run() }
        defer { running.cancel() }
        try await eventually("the phone knows") { phone.received.contains(.offerEnded(.init(id: 7, reason: .complete))) }
        #expect(content("a.jpg") == photo)
    }

    @Test func offersOutsideTheContractAreInvalid() {
        #expect(FileOffer(id: 7, files: 1, size: 0, title: "a").isValid)
        for offer in [
            FileOffer(id: 0, files: 1, size: 0, title: "a"), .init(id: 7, files: 0, size: 0, title: "a"), .init(id: 7, files: 100_001, size: 0, title: "a"),
            .init(id: 7, files: 1, size: -1, title: "a"), .init(id: 7, files: 1, size: 0, title: ""),
        ] { #expect(!offer.isValid) }
        var long = FileOffer(id: 7, files: 1, size: 0, title: "a")
        long.title = String(repeating: "a", count: 256)
        #expect(!long.isValid)
    }

    @Test func anOfferedFileWithoutANameEndsTheSession() async {
        final class Nobody: FileReceiver {
            func start(_ file: FileStart) throws(FileTransferError) {}
            func write(_ bytes: Data) throws(FileTransferError) {}
        }
        let transfers = FileTransfers { _ in }
        let outcome = await withCheckedContinuation { continuation in
            transfers.add(1, from: 0, isOffered: true, to: Nobody(), continuation)
            #expect(throws: SecureChannelError.self) { try transfers.handle(.fileStart(.init(id: 1, size: 5, modified: 1))) }
            transfers.end()
        }
        #expect(throws: FileTransferError.disconnected) { try outcome.get() }
    }
}
