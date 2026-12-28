import Foundation
import OrbynxNoise
import OrbynxProtocol
import Synchronization
import Testing
@testable import orbynx_mac

/// One session with a simulated phone over loopback TCP.
@Suite("DeviceSession", .timeLimit(.minutes(1)))
struct DeviceSessionTests {
    static let mac = DeviceDescription(id: "mac-1", name: "Mac", model: "Mac15,3", os: "macOS 27.2", kind: .computer)
    private let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))

    private func channel(to phone: FakePhone) async throws -> SecureChannel {
        try await .initiate(
            on: TCPConnection(to: phone.endpoint), identity: .generate(config: defaultNoiseConfig()),
            remotePublicKey: phone.identity.publicKey()
        )
    }

    private func open(_ phone: FakePhone) async throws -> DeviceSession {
        try await .open(on: channel(to: phone), with: phone.link(in: store), thisMac: Self.mac)
    }

    @Test func aLinkedPhoneOpensASession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.name = " New name "
        let session = try await open(phone)
        #expect(phone.received == [.hello(Self.mac)])
        #expect(session.phone.name == "New name")

        let run = Task { try await session.run(pingInterval: .milliseconds(20)) }
        try await eventually("pings go on") { phone.pings >= 5 }
        run.cancel()
        try await eventually("cancelling hangs up") { phone.session == nil }
    }

    /// The right key is not enough: the phone must be the one that was linked.
    @Test func otherAnswersAreRefused() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        var wrongId = phone.details, wrongKind = phone.details, badName = phone.details
        (wrongId.id, wrongKind.kind, badName.name) = ("phone-2", .tablet, "a\nb")
        for answer in [PeerMessage.Content.hello(wrongId), .hello(wrongKind), .hello(badName), .pong(.init()), .pairConfirm(.init())] {
            phone.answer = answer
            await #expect(throws: (any Error).self, "\(answer)") { try await open(phone) }
            try await eventually("the Mac hangs up after \(answer)") { phone.session == nil }
        }
    }

    @Test func aPhoneThatRemovedThisMacSaysSo() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.isLinked = false
        await #expect(throws: DeviceSession.Failure.notLinked) { try await open(phone) }

        phone.isLinked = true
        let session = try await open(phone)
        try await phone.session?.send(.notLinked(.init()))
        await #expect(throws: DeviceSession.Failure.notLinked) { try await session.run() }
    }

    @Test func silenceAndUnexpectedMessagesEndIt() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answersPings = false
        let silent = try await open(phone)
        await #expect {
            try await silent.run(pingInterval: .milliseconds(50), silence: .milliseconds(300))
        } throws: { error in
            // The timeout closes the connection, and a ping can notice that first.
            [.network(.timedOut), .network(.connectionClosed)].contains(error as? SecureChannelError)
        }
        for message in [PeerMessage.Content.ping(.init()), .hello(phone.details), .pairAccept(.init())] {
            let session = try await open(phone)
            try await phone.session?.send(message)
            await #expect(throws: SecureChannelError.unexpectedMessage) { try await session.run() }
        }
    }

    @Test func reportsArriveInOrder() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let battery = BatteryStatus(level: 82, state: .charging, source: .usb)
        let screenTime = ScreenTime(access: true, days: [PeerMessageTests.day])
        phone.reports = [.battery(battery), .screenTime(screenTime)]
        let session = try await open(phone)
        var reports: [DeviceSession.Report] = []
        let run = Task { try await session.run { reports.append($0) } }
        defer { run.cancel() }
        session.subscribe()
        try await eventually("both reports") { reports.count == 2 }
        session.subscribe()
        try await eventually("asking again refreshes") { reports.count == 4 }
        #expect(reports == [.battery(battery), .screenTime(screenTime), .battery(battery), .screenTime(screenTime)])
    }

    @Test func reportsOutsideTheContractEndIt() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        for report in [PeerMessage.Content.battery(.init(level: 101, state: .full)), .screenTime(.init(access: true, days: [PeerMessageTests.day, PeerMessageTests.day]))] {
            phone.reports = [report]
            let session = try await open(phone)
            session.subscribe()
            await #expect(throws: SecureChannelError.unexpectedMessage) { try await session.run() }
        }
    }

    // MARK: - Files

    private static let page = Page(items: [PeerMessageTests.folder, PeerMessageTests.photo], next: "x", total: 9)

    @Test func eachRequestForAFolderGetsItsOwnAnswer() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        // The second request is answered first, and once more than it was asked.
        var held: [PeerMessage.Content] = []
        phone.answerFiles = { request in
            if request.path == "first" {
                held = [.files(.init(id: request.id, page: Self.page))]
                return []
            }
            let failure = PeerMessage.Content.filesFailed(.init(id: request.id, reason: .noAccess))
            return [failure, failure] + held
        }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        let first = Task { try await session.files(in: "first", page: .init(limit: 5, cursor: "c")) }
        try await eventually("asked") { !held.isEmpty }
        await #expect(throws: FileListError.noAccess) { try await session.files(in: "a/b", page: .init()) }
        #expect(try await first.value == Self.page)
        #expect(phone.received.suffix(2) == [
            .listFiles(.init(id: 1, path: "first", page: .init(limit: 5, cursor: "c"))), .listFiles(.init(id: 2, path: "a/b", page: .init())),
        ])
    }

    @Test func aPhoneThatNeverAnswersTimesOut() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try await session.run(pingInterval: .milliseconds(20)) }
        defer { run.cancel() }
        await #expect(throws: FileListError.timedOut) { try await session.files(in: "", page: .init(), timeout: .milliseconds(80)) }

        phone.answerFiles = { [.files(.init(id: 1, page: Self.page)), .files(.init(id: $0.id, page: Self.page))] }
        #expect(try await session.files(in: "", page: .init()) == Self.page, "the late answer is ignored")
    }

    @Test func theEndOfTheSessionEndsEveryRequest() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try? await session.run() }
        phone.answerFiles = { [phone] _ in phone.session?.close(); return [] }
        await #expect(throws: FileListError.disconnected) { try await session.files(in: "", page: .init()) }
        await run.value
        await #expect(throws: FileListError.disconnected, "asked too late") { try await session.files(in: "", page: .init()) }
    }

    @Test func aFolderOutsideTheContractEndsTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerFiles = { [.files(.init(id: $0.id, page: .init(items: [.init(name: "a/b", kind: .file, modified: 1)], total: 1)))] }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        await #expect(throws: FileListError.disconnected) { try await session.files(in: "", page: .init()) }
        await #expect(throws: SecureChannelError.unexpectedMessage) { try await run.value }
    }

    // MARK: - Downloads

    /// Keeps the content in memory.
    private nonisolated final class Receiver: FileReceiver {
        let content = Mutex(Data())
        let started = Mutex<FileStart?>(nil)
        let failure: FileTransferError?

        init(failure: FileTransferError? = nil) { self.failure = failure }

        func start(_ file: FileStart) throws(FileTransferError) { started.withLock { $0 = file } }
        func write(_ bytes: Data) throws(FileTransferError) {
            if let failure { throw failure }
            content.withLock { $0 += bytes }
        }
    }

    private nonisolated static func parts(_ id: Int32, _ parts: [String], size: Int64) -> [PeerMessage.Content] {
        [.fileStart(.init(id: id, size: size, modified: 5))] + parts.map { .fileData(.init(id: id, content: Data($0.utf8))) }
    }

    @Test func filesArriveNextToEverythingElse() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerFiles = { [.files(.init(id: $0.id, page: Self.page))] }
        // Both files are sent in turns once the second is asked for.
        phone.answerDownload = { request in
            guard request.id == 2 else { return [] }
            let (a, b) = (Self.parts(1, ["ab", "cd"], size: 4), Self.parts(2, ["xy"], size: 10))
            return [a[0], b[0], a[1], b[1], a[2], .fileEnd(.init(id: 1)), .fileEnd(.init(id: 2))]
        }
        let session = try await open(phone)
        let run = Task { try await session.run(pingInterval: .milliseconds(20)) }
        defer { run.cancel() }
        let (first, second) = (Receiver(), Receiver())
        let one = Task { try await session.download("a", from: 0, to: first) }
        try await eventually("asked") { phone.received.contains(.downloadFile(.init(id: 1, path: "a", offset: 0))) }
        try await session.download("b/c", from: 8, to: second)
        try await one.value
        #expect(first.content.withLock { $0 } == Data("abcd".utf8))
        #expect(second.content.withLock { $0 } == Data("xy".utf8), "only what is missing")
        #expect(second.started.withLock { $0 } == .init(id: 2, size: 10, modified: 5))
        #expect(phone.received.contains(.downloadFile(.init(id: 2, path: "b/c", offset: 8))))
        #expect(try await session.files(in: "", page: .init()) == Self.page)
    }

    @Test func aDownloadThatFailsLeavesTheSessionOpen() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerDownload = { request in
            Self.parts(request.id, ["ab"], size: 4) + [request.path == "disk" ? .fileData(.init(id: request.id, content: Data("cd".utf8))) : .downloadFailed(.init(id: request.id, reason: .changed))]
        }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        await #expect(throws: FileTransferError.changed) { try await session.download("a", from: 0, to: Receiver()) }
        #expect(!phone.received.contains(.cancelDownload(.init(id: 1))), "the phone knows")
        await #expect(throws: FileTransferError.notSaved("full")) { try await session.download("disk", from: 0, to: Receiver(failure: .notSaved("full"))) }
        try await eventually("the phone is told to stop") { phone.received.last == .cancelDownload(.init(id: 2)) }
        #expect(phone.session != nil)
    }

    @Test func cancellingStopsThePhoneToo() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerDownload = { Self.parts($0.id, ["ab"], size: 4) }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        let receiver = Receiver()
        let download = Task { try await session.download("a", from: 0, to: receiver) }
        try await eventually("a part is here") { receiver.content.withLock { $0.count } == 2 }
        download.cancel()
        await #expect(throws: FileTransferError.cancelled) { try await download.value }
        try await eventually("told") { phone.received.last == .cancelDownload(.init(id: 1)) }

        // What was on its way is ignored, even if it breaks the rules.
        for message in [PeerMessage.Content.fileData(.init(id: 1, content: Data("cdefgh".utf8))), .fileEnd(.init(id: 1)), .downloadFailed(.init(id: 1, reason: .changed))] {
            try await phone.session?.send(message)
        }
        phone.answerDownload = { Self.parts($0.id, ["ab"], size: 2) + [.fileEnd(.init(id: $0.id))] }
        try await session.download("b", from: 0, to: Receiver())
        #expect(receiver.content.withLock { $0.count } == 2)

        let early = Task { try await session.download("c", from: 0, to: Receiver()) }
        early.cancel()
        await #expect(throws: FileTransferError.cancelled, "before it started") { try await early.value }
    }

    @Test func aFileOutsideTheContractEndsTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let start = PeerMessage.Content.fileStart(.init(id: 1, size: 4, modified: 5)), part = PeerMessage.Content.fileData(.init(id: 1, content: Data("abc".utf8)))
        for (index, answers) in [
            [.fileData(.init(id: 1, content: Data()))], [start, .fileData(.init(id: 1, content: Data()))],
            [part], [start, start], [start, part, part], [start, part, .fileEnd(.init(id: 1))], [.fileEnd(.init(id: 1))],
            [.fileStart(.init(id: 1, size: -1, modified: 5))], [.fileStart(.init(id: 1, size: 4, modified: -1))],
            [.listFiles(.init(id: 1, path: "", page: .init(limit: 1))), .listFiles(.init())], [.stopMirror(.init())],
        ].enumerated() {
            phone.answerDownload = { _ in answers }
            let session = try await open(phone)
            let run = Task { try await session.run() }
            await #expect(throws: FileTransferError.disconnected, "\(index)") { try await session.download("a", from: 0, to: Receiver()) }
            await #expect(throws: SecureChannelError.unexpectedMessage, "\(index)") { try await run.value }
            await #expect(throws: FileTransferError.disconnected, "too late") { try await session.download("a", from: 0, to: Receiver()) }
        }
    }

    // MARK: - Photos

    private static func photo(_ id: Int, path: String = "DCIM/a.jpg") -> Photo { .init(id: "\(id)", path: path, taken: 1, size: 5) }

    /// The thumbnails that the phone was asked for.
    private func asked(_ phone: FakePhone) -> [String] {
        phone.received.compactMap { if case .loadThumbnail(let request) = $0 { request.photo } else { nil } }
    }

    @Test func albumsPhotosAndFoldersShareTheMessageForAFailure() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let photos = Page(items: [Self.photo(1)], total: 1)
        let albums = Page(items: [PhotoAlbum(id: "DCIM", name: "DCIM", kind: .folder, count: 1, cover: Self.photo(1))], total: 1)
        phone.answerFiles = { [.filesFailed(.init(id: $0.id, reason: .notFound))] }
        phone.answerPhotos = { message in
            if case .listAlbums(let request) = message {
                return [!request.page.hasCursor ? .albums(.init(id: request.id, page: albums)) : .filesFailed(.init(id: request.id, reason: .noAccess))]
            }
            guard case .listPhotos(let request) = message, request.album == "DCIM" else { return [] }
            return [!request.page.hasCursor ? .photos(.init(id: request.id, page: photos)) : .filesFailed(.init(id: request.id, reason: .noAccess))]
        }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        async let first = session.photos(in: "DCIM", page: .init())
        async let firstAlbums = session.albums(page: .init())
        await #expect(throws: FileListError.notFound) { try await session.files(in: "", page: .init()) }
        #expect(try await first == photos)
        #expect(try await firstAlbums == albums)
        await #expect(throws: FileListError.noAccess) { try await session.albums(page: .init(cursor: "x")) }
        await #expect(throws: FileListError.noAccess) { try await session.photos(in: "DCIM", page: .init(cursor: "x")) }
        phone.answerPhotos = { _ in [] }
        await #expect(throws: FileListError.timedOut) { try await session.photos(in: "DCIM", page: .init(), timeout: .milliseconds(20)) }
        let waiting = Task { try await session.photos(in: "DCIM", page: .init()) }
        try await eventually("asked") { phone.received.count { if case .listPhotos = $0 { true } else { false } } == 4 }
        phone.session?.close()
        await #expect(throws: FileListError.disconnected) { try await waiting.value }
    }

    @Test func anAlbumOutsideTheContractEndsTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerPhotos = { _ in [.albums(.init(id: 1, page: .init(items: [.init(id: "a", name: "a", kind: .folder, count: -1)], total: 1)))] }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        await #expect(throws: FileListError.disconnected) { try await session.albums(page: .init()) }
        await #expect(throws: SecureChannelError.unexpectedMessage) { try await run.value }
    }

    @Test func aPhotoOutsideTheContractEndsTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        for path in ["", "/a.jpg", "../a.jpg", "DCIM//a.jpg", "DCIM/"] {
            phone.answerPhotos = { _ in [.photos(.init(id: 1, page: .init(items: [Self.photo(1, path: path)], total: 1)))] }
            let session = try await open(phone)
            let run = Task { try await session.run() }
            await #expect(throws: FileListError.disconnected) { try await session.photos(in: "DCIM", page: .init()) }
            await #expect(throws: SecureChannelError.unexpectedMessage) { try await run.value }
        }
    }

    /// Scrolling fast asks for hundreds, and most are gone from the screen before their turn.
    @Test func onlyThumbnailsThatAreStillWantedAreAskedFor() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        var tasks: [Task<Data?, Never>] = []
        for id in 1...20 {
            tasks.append(Task { await session.thumbnail(of: "\(id)") })
            await Task.yield()
        }
        try await eventually("the first ones") { asked(phone).count == 8 }
        for task in tasks[8..<18] { task.cancel() } // Waiting.
        tasks[0].cancel() // Asked for already, so it still counts.
        for task in tasks[8..<18] { #expect(await task.value == nil) }
        #expect(await tasks[0].value == nil)
        #expect(asked(phone).count == 8)

        phone.answerPhotos = { message in
            guard case .loadThumbnail(let request) = message else { return [] }
            return [.thumbnail(.init(id: request.id, jpeg: Data(request.photo.utf8)))]
        }
        for id: Int32 in 1...8 { try await phone.session?.send(.thumbnail(.init(id: id, jpeg: id == 2 ? Data() : Data("\(id)".utf8)))) }
        #expect(await tasks[1].value == nil, "the phone has none")
        for index in [2, 7, 18, 19] { #expect(await tasks[index].value == Data("\(index + 1)".utf8)) }
        #expect(asked(phone).suffix(2) == ["19", "20"])
        try await phone.session?.send(.thumbnail(.init(id: 99, jpeg: Data())))
        #expect(await session.thumbnail(of: "21") == Data("21".utf8), "an answer that nobody waits for is ignored")
    }

    // MARK: - Texts

    private static let text = TextMessage(id: "1", text: "Hi", time: 1, mine: false)

    @Test func listsConversationsTextsAndContacts() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let conversation = Conversation(id: "3", recipients: [.init(number: "123")], text: Self.text, unread: 1, canReply: true)
        let contact = PhoneContact(name: "Maya", number: "123")
        phone.answerTexts = { message in
            switch message {
            case .listConversations(let request): [.conversations(.init(id: request.id, page: .init(items: [conversation], next: request.hasQuery ? request.query : nil, total: 5)))]
            case .listTexts(let request): [.texts(.init(id: request.id, page: .init(items: [Self.text], next: request.conversation, total: 1)))]
            case .listContacts(let request): [.contacts(.init(id: request.id, page: .init(items: [contact], next: request.hasQuery ? request.query : nil, total: 1)))]
            default: []
            }
        }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        #expect(try await session.conversations(matching: "ma", page: .init()) == .init(items: [conversation], next: "ma", total: 5))
        #expect(try await session.texts(in: "3", page: .init()) == .init(items: [Self.text], next: "3", total: 1))
        #expect(try await session.contacts(matching: nil, page: .init()) == .init(items: [contact], total: 1))

        phone.answerTexts = { message in
            guard case .listTexts(let request) = message else { return [] }
            return [.filesFailed(.init(id: request.id, reason: .noAccess))]
        }
        await #expect(throws: FileListError.noAccess) { try await session.texts(in: "3", page: .init()) }
        await #expect(throws: FileListError.timedOut) { try await session.contacts(matching: nil, page: .init(), timeout: .milliseconds(20)) }
        let waiting = Task { try await session.conversations(matching: nil, page: .init()) }
        try await eventually("asked") { phone.received.count { if case .listConversations = $0 { true } else { false } } == 2 }
        phone.session?.close()
        await #expect(throws: FileListError.disconnected) { try await waiting.value }
    }

    @Test func aTextOutsideTheContractEndsTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        phone.answerTexts = { _ in [.texts(.init(id: 1, page: .init(items: [.init(id: "", text: "a", time: 1, mine: false)], total: 1)))] }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        await #expect(throws: FileListError.disconnected) { try await session.texts(in: "3", page: .init()) }
        await #expect(throws: SecureChannelError.unexpectedMessage) { try await run.value }
    }

    @Test func sendsATextAndSaysWhatBecameOfIt() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        var failure: SendTextResult.Failure?
        phone.answerTexts = { message in
            guard case .sendText(let request) = message else { return [] }
            return [.textResult(.init(request: request.request, conversation: failure == nil ? "3" : nil, failure: failure))]
        }
        #expect(try await session.send("Hi", to: "+15550100") == "3")
        #expect(phone.received.last == .sendText(.init(request: 1, to: "+15550100", text: "Hi")))
        for (answer, error) in [(SendTextResult.Failure.noAccess, TextSendError.noAccess), (.noService, .noService), (.failed, .refused), (.unconfirmed, .unconfirmed)] {
            failure = answer
            await #expect(throws: error) { try await session.send("Hi", to: "123") }
        }

        // The phone would end the session, so it is never asked.
        let asked = phone.received.count
        for (text, number) in [(" ", "123"), ("Hi", "12"), ("Hi", "555 0100"), (String(repeating: "a", count: 1_601), "123")] {
            await #expect(throws: TextSendError.refused) { try await session.send(text, to: number) }
        }
        #expect(phone.received.count == asked)
    }

    /// It may have been sent, so nobody may say that it was not.
    @Test func aTextWithoutAnAnswerIsUnconfirmed() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        await #expect(throws: TextSendError.unconfirmed) { try await session.send("Hi", to: "123", timeout: .milliseconds(20)) }

        // That one still counts at the phone.
        let waiting = (2...16).map { number in Task { try await session.send("\(number)", to: "123") } }
        try await eventually("all on their way") { phone.received.count { if case .sendText = $0 { true } else { false } } == 16 }
        await #expect(throws: TextSendError.refused) { try await session.send("One more", to: "123") }

        phone.session?.close()
        for text in waiting { await #expect(throws: TextSendError.unconfirmed) { try await text.value } }
        _ = await run.result
        await #expect(throws: TextSendError.offline) { try await session.send("Hi", to: "123") }
    }

    // MARK: - Calls

    @Test func handlesCalls() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        defer { run.cancel() }
        var failure: CallResult.Failure?
        phone.answerCalls = { message in
            switch message {
            case .listCalls(let request): [.calls(.init(id: request.id, page: .init(items: [.init(id: "1", kind: .missed, time: 1)], total: 1)))]
            case .placeCall(let request): [.callResult(.init(request: request.request, failure: failure))]
            case .controlCall(let request): [.callResult(.init(request: request.request, failure: failure))]
            case .changeCallAudio(let request): [.callResult(.init(request: request.request, failure: failure))]
            default: []
            }
        }
        #expect(try await session.calls(matching: "maya", missed: true, page: .init(limit: 5)).items.map(\.id) == ["1"])
        #expect(phone.received.last == .listCalls(.init(id: 1, page: .init(limit: 5), query: "maya", missed: true)))
        try await session.placeCall(to: "+15550100")
        try await session.control(call: "c1", .answer)
        try await session.setCallMuted(true)
        try await session.useCallDevice("b1")
        #expect(phone.received.suffix(4) == [
            .placeCall(.init(request: 1, to: "+15550100")), .controlCall(.init(request: 2, call: "c1", action: .answer)),
            .changeCallAudio(.init(request: 3, muted: true)), .changeCallAudio(.init(request: 4, device: "b1")),
        ])
        for (answer, error) in [(CallResult.Failure.noAccess, CallError.noAccess), (.gone, .gone), (.failed, .failed)] {
            failure = answer
            await #expect(throws: error) { try await session.control(call: "c1", .end) }
        }
        // The phone would end the session, so it is never asked.
        let asked = phone.received.count
        for number in ["", "12", "555 0100", "*#06#"] { await #expect(throws: CallError.failed) { try await session.placeCall(to: number) } }
        #expect(phone.received.count == asked)
    }

    @Test func callsWithoutAnAnswerEnd() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let session = try await open(phone)
        let run = Task { try await session.run() }
        // One that nobody waits for any more still counts at the phone.
        let waiting = (1...16).map { number in Task { try await session.control(call: "c\(number)", .end) } }
        try await eventually("all on their way") { phone.received.count { if case .controlCall = $0 { true } else { false } } == 16 }
        await #expect(throws: CallError.failed) { try await session.control(call: "c", .end) }
        phone.session?.close()
        for command in waiting { await #expect(throws: CallError.disconnected) { try await command.value } }
        _ = await run.result
        await #expect(throws: CallError.offline) { try await session.control(call: "c", .end) }
    }

    @Test func callsOutsideTheContractEndTheSession() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let twice = PhoneCall(id: "c1", state: .ringing)
        for message in [
            PeerMessage.Content.callState(.init(access: true, calls: [twice, twice])), .callState(.init(access: true, calls: [.init(id: "", state: .active)])),
            .calls(.init(id: 1, page: .init(items: [.init(id: "1", kind: .missed, time: -1)], total: 1))),
        ] {
            let session = try await open(phone)
            let run = Task { try await session.run() }
            try await phone.session?.send(message)
            await #expect(throws: SecureChannelError.unexpectedMessage) { try await run.value }
        }
    }

    /// Many times: hanging up too early loses the message only sometimes.
    @Test func unlinkingAlwaysReachesThePhone() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        for round in 1...30 {
            let session = try await open(phone)
            let run = Task { try? await session.run(pingInterval: .milliseconds(1)) }
            if round.isMultiple(of: 2) { try await Task.sleep(for: .milliseconds(5)) } // Otherwise before it runs.
            session.unlink()
            await run.value
            try await eventually("round \(round)") { phone.received.count { $0 == .notLinked(.init()) } == round }
        }
    }
}

/// Waits up to 5 s for `condition`.
func eventually(
    _ what: Comment, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool
) async throws {
    for _ in 0..<1000 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
    try #require(condition(), what, sourceLocation: sourceLocation)
}
