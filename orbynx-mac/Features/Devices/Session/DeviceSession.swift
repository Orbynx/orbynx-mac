import Foundation
import OrbynxProtocol

/// An open, encrypted session with one linked phone. This Mac always opens it.
final class DeviceSession {
    enum Failure: Error {
        /// The phone proved its identity, and says that it removed this Mac.
        case notLinked
    }

    /// Something the phone published because this Mac subscribed to it. Validated.
    enum Report: Equatable {
        case battery(BatteryStatus)
        case screenTime(ScreenTime)
        case notificationSync(NotificationSync)
        case notificationPosted(PhoneNotification)
        case notificationsRemoved([String])
        case textsChanged(TextsChange)
        /// It can show its screen on this Mac.
        case mirrorReady
        /// Whether its user allows this Mac to control it while it shows its screen.
        case control(access: Bool)
        /// The calls that it has now.
        case calls(CallState)
        /// Whether its user shares what is copied there.
        case clipboard(access: Bool)
        /// Someone copied a text there.
        case copied(ClipboardText)
        /// It can take files that this Mac offers.
        case offerReady
        /// It wants to send files to this Mac.
        case offered(FileOffer)
        /// It takes back the offer with this id.
        case offerWithdrawn(Int64)
    }

    /// Tells it apart from earlier sessions with the same phone.
    let id = UUID()
    /// What the phone says about itself now. Validated.
    let phone: DeviceDetails

    private let channel: SecureChannel
    /// One task sends, because Noise messages must leave in the order they
    /// were encrypted.
    private let queue = Outbox()

    /// Who waits for the answer to each request for a page of something, by its id.
    private typealias Waiting<Item: Equatable & Sendable> = [Int32: CheckedContinuation<Result<Page<Item>, FileListError>, Never>]
    private var fileRequests: Waiting<FileEntry> = [:]
    private var photoRequests: Waiting<Photo> = [:]
    private var albumRequests: Waiting<PhotoAlbum> = [:]
    private var conversationRequests: Waiting<Conversation> = [:]
    private var textRequests: Waiting<TextMessage> = [:]
    private var contactRequests: Waiting<PhoneContact> = [:]
    private var callRequests: Waiting<CallRecord> = [:]
    /// For all of them, because they share the message for a failure.
    private var lastListRequest: Int32 = 0

    /// Who waits for each thumbnail, by the number of its request.
    private var thumbnailRequests: [Int32: CheckedContinuation<Data?, Never>] = [:]
    private var lastThumbnailRequest: Int32 = 0
    /// Those that the phone has not answered, also if nobody waits any more:
    /// the phone counts them too.
    private var openThumbnails: Set<Int32> = []
    /// Those that would be too many at once. They leave when nobody waits any
    /// more, so the user gets what is on the screen now.
    private var waitingThumbnails: [ThumbnailRequest] = []

    /// Who waits until each text is sent, by its request number.
    private var outgoingTexts: [Int32: CheckedContinuation<Result<Conversation.ID?, TextSendError>, Never>] = [:]
    private var lastOutgoingText: Int32 = 0
    /// Those that the phone has not answered, also if nobody waits any more.
    private var openOutgoingTexts: Set<Int32> = []

    /// Who waits until the phone did something with a call, by its request number.
    private var callCommands: [Int32: CheckedContinuation<Result<Void, CallError>, Never>] = [:]
    private var lastCallCommand: Int32 = 0
    /// Those that the phone has not answered, also if nobody waits any more.
    private var openCallCommands: Set<Int32> = []

    /// A picture of a notification. Without `data`, the phone has it no more.
    struct Picture {
        let data: Data?
    }

    /// Who waits for the result of each command, by its request number.
    private var commands: [Int32: CheckedContinuation<Result<Void, NotificationActionError>, Never>] = [:]
    private var lastCommand: Int32 = 0
    /// Who waits for each picture, by its id.
    private var pictures: [String: CheckedContinuation<Result<Picture, NotificationActionError>, Never>] = [:]
    /// Commands and pictures that the phone has not answered. It also counts
    /// those that nobody waits for any more, because the phone does too.
    private var openRequests = 0
    /// Those that would be too many at once.
    private var waitingRequests: [PeerMessage.Content] = []

    /// The files on their way. Handled off the main actor.
    private let transfers: FileTransfers
    private var lastTransfer: Int32 = 0
    /// The phone's screen. Handled off the main actor too.
    private let screen: ScreenStream
    private var lastMirror: Int32 = 0
    /// The files that this Mac sends. Handled off the main actor as well.
    private let offers: FileOffers
    private var onReport: (Report) -> Void = { _ in }
    private var isOver = false

    private init(channel: SecureChannel, phone: DeviceDetails) {
        self.channel = channel
        self.phone = phone
        transfers = FileTransfers { [queue] in queue.yield($0) }
        screen = ScreenStream { [queue] in queue.yield($0) }
        offers = FileOffers(outbox: queue)
    }

    /// Greets the phone at the other end of `channel`, whose handshake proved
    /// that it holds the key pinned for `device`. Closes `channel` if it fails.
    ///
    /// - Throws: `Failure.notLinked` if the phone removed this Mac.
    static func open(
        on channel: SecureChannel, with device: LinkedDevice, thisMac: DeviceDescription
    ) async throws -> DeviceSession {
        do {
            try await channel.send(.hello(thisMac))
            switch try await channel.receive(timeout: .seconds(10)) {
            case .hello(let phone) where phone.id == device.id && LinkedDevice.Kind(phone.kind) == device.kind:
                let details = DeviceDetails(name: phone.name, model: phone.model, operatingSystem: phone.os, kind: device.kind)
                return DeviceSession(channel: channel, phone: try details.validated())
            case .notLinked:
                throw Failure.notLinked
            default:
                throw SecureChannelError.unexpectedMessage
            }
        } catch {
            channel.close()
            throw error
        }
    }

    /// Keeps the session until it ends or the task is cancelled, then closes
    /// it. Call it once.
    ///
    /// - Parameters:
    ///   - pingInterval: shared contract, like `silence`.
    ///   - silence: how long the phone may say nothing.
    ///   - sharing: what the phone gets when it asks for something of this Mac.
    ///   - onReport: called with everything the phone publishes.
    /// - Throws: why it ended. `Failure.notLinked` if the phone removed this Mac.
    func run(
        pingInterval: Duration = .seconds(10), silence: Duration = .seconds(25), sharing: MacSharing = .nothing,
        onReport: @escaping (Report) -> Void = { _ in }
    ) async throws {
        defer {
            channel.close()
            isOver = true
            transfers.end()
            screen.end()
            offers.end()
            let listRequests = [Int32](fileRequests.keys) + photoRequests.keys + albumRequests.keys
                + conversationRequests.keys + textRequests.keys + contactRequests.keys + callRequests.keys
            for id in listRequests { listFailed(id, .disconnected) }
            for id in outgoingTexts.keys { answerText(id, with: .failure(.unconfirmed)) }
            for id in callCommands.keys { answerCallCommand(id, with: .failure(.disconnected)) }
            for id in thumbnailRequests.keys { answerThumbnail(id, with: nil) }
            for id in commands.keys { answerCommand(id, with: .failure(.disconnected)) }
            for id in pictures.keys { answerPicture(id, with: .failure(.disconnected)) }
        }
        self.onReport = onReport
        let requests = PhoneRequests(sharing: sharing, outbox: queue)
        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            group.addTask { [queue, channel] in
                for await item in queue.items {
                    try await channel.send(item.message)
                    item.onSent?()
                }
                // `unlink` was the last message. The phone hangs up when it
                // has read it: closing first could destroy it on its way.
                try await Task.sleep(for: .seconds(2))
            }
            group.addTask { [queue] in
                while true {
                    try await Task.sleep(for: pingInterval)
                    queue.yield(.ping(.init()))
                }
            }
            group.addTask { await requests.run() }
            group.addTask { [offers] in await offers.run() }
            // Not on the main actor: a file comes in hundreds of messages each
            // second. While one is written to the disk, nothing more is read,
            // so the phone never sends faster than this Mac can save. The
            // same goes for the frames of its screen.
            group.addTask { [channel, transfers, screen, offers] in
                while true {
                    let message = try await channel.receive(timeout: silence)
                    if try !transfers.handle(message), try !screen.handle(message),
                       try !offers.handle(message), try !requests.handle(message) {
                        try await self.handle(message)
                    }
                }
            }
            try await group.next()
        }
    }

    /// Everything but the content of files and of the screen. On the main actor, like everyone
    /// who waits for an answer.
    private func handle(_ message: PeerMessage.Content) throws {
        switch message {
        case .pong: break
        case .battery(let status) where status.isValid: onReport(.battery(status))
        case .screenTime(let screenTime) where screenTime.isValid: onReport(.screenTime(screenTime))
        case .files(let list) where list.isValid: answer(\.fileRequests, list.id, with: .success(list.page))
        case .filesFailed(let failure): listFailed(failure.id, FileListError(failure.reason))
        case .photos(let list) where list.isValid: answer(\.photoRequests, list.id, with: .success(list.page))
        case .albums(let list) where list.isValid: answer(\.albumRequests, list.id, with: .success(list.page))
        case .thumbnail(let thumbnail):
            openThumbnails.remove(thumbnail.id)
            answerThumbnail(thumbnail.id, with: thumbnail.jpeg.isEmpty ? nil : thumbnail.jpeg)
            askForThumbnails()
        case .textsChanged(let change): onReport(.textsChanged(change))
        case .mirrorReady: onReport(.mirrorReady)
        case .offerReady: onReport(.offerReady)
        case .offerFiles(let offer) where offer.isValid: onReport(.offered(offer))
        case .withdrawOffer(let withdrawn): onReport(.offerWithdrawn(withdrawn.id))
        case .controlState(let state): onReport(.control(access: state.access))
        case .conversations(let list) where list.isValid: answer(\.conversationRequests, list.id, with: .success(list.page))
        case .texts(let list) where list.isValid: answer(\.textRequests, list.id, with: .success(list.page))
        case .contacts(let list) where list.isValid: answer(\.contactRequests, list.id, with: .success(list.page))
        case .textResult(let result):
            openOutgoingTexts.remove(result.request)
            answerText(result.request, with: result.hasFailure ? .failure(.init(result.failure)) : .success(result.hasConversation ? result.conversation : nil))
        case .callState(let state) where state.isValid: onReport(.calls(state))
        case .clipboardState(let state): onReport(.clipboard(access: state.access))
        case .clipboardText(let text) where text.isValid: onReport(.copied(text))
        case .calls(let list) where list.isValid: answer(\.callRequests, list.id, with: .success(list.page))
        case .callResult(let result):
            openCallCommands.remove(result.request)
            answerCallCommand(result.request, with: result.hasFailure ? .failure(.init(result.failure)) : .success(()))
        case .notificationSync(let sync) where sync.isValid: onReport(.notificationSync(sync))
        case .notificationPosted(let notification) where notification.isValid: onReport(.notificationPosted(notification))
        case .notificationsRemoved(let removed): onReport(.notificationsRemoved(removed.ids))
        case .notificationResult(let result):
            requestAnswered()
            answerCommand(result.request, with: result.hasFailure ? .failure(.init(result.failure)) : .success(()))
        case .image(let image) where image.isValid:
            requestAnswered()
            answerPicture(image.id, with: .success(.init(data: image.pngOrNil)))
        case .notLinked: throw Failure.notLinked
        default: throw SecureChannelError.unexpectedMessage
        }
    }

    /// Asks the phone for the current value of `topics`, and for every change.
    /// It replaces the last subscription. Calling it again refreshes them.
    func subscribe(to topics: [Subscribe.Topic] = Subscribe.allTopics) {
        queue.yield(.subscribe(.init(topics: topics)))
    }

    /// Asks the phone for one page of a folder. Needs `run`, which reads the answer.
    ///
    /// - Parameter path: from the top of the phone's storage. Empty for the top.
    func files(
        in path: String, page: PageRequest, timeout: Duration = .seconds(15)
    ) async throws(FileListError) -> Page<FileEntry> {
        try await list(\.fileRequests, timeout) { .listFiles(.init(id: $0, path: path, page: page)) }
    }

    /// Asks the phone for one page of its albums. The same rules as for `files`.
    func albums(page: PageRequest, timeout: Duration = .seconds(15)) async throws(FileListError) -> Page<PhotoAlbum> {
        try await list(\.albumRequests, timeout) { .listAlbums(.init(id: $0, page: page)) }
    }

    /// Asks the phone for one page of an album, the newest photo first. The
    /// same rules as for `files`.
    ///
    /// - Parameter album: `PhotoAlbum.id`. `nil` for all photos.
    func photos(in album: String?, page: PageRequest, timeout: Duration = .seconds(15)) async throws(FileListError) -> Page<Photo> {
        try await list(\.photoRequests, timeout) { .listPhotos(.init(id: $0, page: page, album: album)) }
    }

    /// Asks the phone for one page of its conversations, the newest first. The
    /// same rules as for `files`. Needs a phone that has sent `textsChanged`,
    /// like the other requests for texts: an older one would end the session.
    ///
    /// - Parameter query: only those whose name, number or texts contain it.
    func conversations(matching query: String?, page: PageRequest, timeout: Duration = .seconds(15)) async throws(FileListError) -> Page<Conversation> {
        try await list(\.conversationRequests, timeout) { .listConversations(.init(id: $0, page: page, query: query)) }
    }

    /// Asks the phone for one page of a conversation, the newest text first.
    func texts(in conversation: Conversation.ID, page: PageRequest, timeout: Duration = .seconds(15)) async throws(FileListError) -> Page<TextMessage> {
        try await list(\.textRequests, timeout) { .listTexts(.init(id: $0, conversation: conversation, page: page)) }
    }

    /// Asks the phone for one page of its contacts, by name.
    func contacts(matching query: String?, page: PageRequest, timeout: Duration = .seconds(15)) async throws(FileListError) -> Page<PhoneContact> {
        try await list(\.contactRequests, timeout) { .listContacts(.init(id: $0, page: page, query: query)) }
    }

    /// Tells the phone up to which text its conversation was seen here. It
    /// answers with `textsChanged` if that changed something.
    func markRead(_ conversation: Conversation.ID, upTo text: TextMessage.ID) {
        queue.yield(.markRead(.init(conversation: conversation, text: text)))
    }

    /// Has the phone send a text, and waits until the mobile network has taken
    /// it. It is never sent again by itself. The phone sends one after the
    /// other, so this can wait for others.
    ///
    /// - Parameters:
    ///   - number: from `SendTextRequest.number(from:)`.
    ///   - timeout: longer than the phone waits, which is 40 s.
    /// - Returns: the conversation it is in, if the phone knows it.
    func send(_ text: String, to number: String, timeout: Duration = .seconds(60)) async throws(TextSendError) -> Conversation.ID? {
        guard !isOver else { throw .offline }
        let request = SendTextRequest(request: lastOutgoingText + 1, to: number, text: text)
        // The phone would end the session.
        guard request.isValid, openOutgoingTexts.count < SendTextRequest.maxOpen else { throw .refused }
        lastOutgoingText = request.request
        openOutgoingTexts.insert(request.request)
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerText(request.request, with: .failure(.unconfirmed))
        }
        defer { deadline.cancel() }
        return try await withCheckedContinuation { continuation in
            outgoingTexts[request.request] = continuation
            queue.yield(.sendText(request))
        }.get()
    }

    private func answerText(_ request: Int32, with result: Result<Conversation.ID?, TextSendError>) {
        outgoingTexts.removeValue(forKey: request)?.resume(returning: result)
    }

    /// Asks the phone for one page of its history of calls, the newest first.
    /// The same rules as for `files`. Needs a phone that has sent `callState`,
    /// like the other requests for calls: an older one would end the session.
    ///
    /// - Parameters:
    ///   - query: only those whose name or number contains it.
    ///   - missed: only missed calls.
    func calls(
        matching query: String?, missed: Bool, page: PageRequest, timeout: Duration = .seconds(15)
    ) async throws(FileListError) -> Page<CallRecord> {
        try await list(\.callRequests, timeout) { .listCalls(.init(id: $0, page: page, query: query, missed: missed)) }
    }

    /// Has the phone call someone. Returns once it has accepted that: the call follows as a report.
    ///
    /// - Parameter number: from `SendTextRequest.number(from:)`.
    func placeCall(to number: String) async throws(CallError) {
        guard PlaceCall(request: 0, to: number).isValid else { throw .failed }
        try await handleCall { .placeCall(.init(request: $0, to: number)) }
    }

    /// Answers a call, ends it, and more.
    ///
    /// - Parameter id: `PhoneCall.id`.
    func control(call id: String, _ action: CallAction) async throws(CallError) {
        try await handleCall { .controlCall(.init(request: $0, call: id, action: action)) }
    }

    /// Mutes the phone's calls: the others hear nothing.
    func setCallMuted(_ muted: Bool) async throws(CallError) {
        try await handleCall { .changeCallAudio(.init(request: $0, muted: muted)) }
    }

    /// Moves the sound of the phone's calls.
    ///
    /// - Parameter device: `CallAudio.Device.id`.
    func useCallDevice(_ device: String) async throws(CallError) {
        try await handleCall { .changeCallAudio(.init(request: $0, device: device)) }
    }

    /// - Parameter message: makes the message for a request number.
    private func handleCall(timeout: Duration = .seconds(12), _ message: (Int32) -> PeerMessage.Content) async throws(CallError) {
        guard !isOver else { throw .offline }
        // The phone would end the session.
        guard openCallCommands.count < CallResult.maxOpen else { throw .failed }
        lastCallCommand += 1
        let id = lastCallCommand
        let message = message(id)
        openCallCommands.insert(id)
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerCallCommand(id, with: .failure(.timedOut))
        }
        defer { deadline.cancel() }
        try await withCheckedContinuation { continuation in
            callCommands[id] = continuation
            queue.yield(message)
        }.get()
    }

    private func answerCallCommand(_ id: Int32, with result: Result<Void, CallError>) {
        callCommands.removeValue(forKey: id)?.resume(returning: result)
    }

    /// - Parameter request: makes the message for a request number.
    private func list<Item>(
        _ waiting: ReferenceWritableKeyPath<DeviceSession, Waiting<Item>>, _ timeout: Duration, _ request: (Int32) -> PeerMessage.Content
    ) async throws(FileListError) -> Page<Item> {
        guard !isOver else { throw .disconnected }
        lastListRequest += 1
        let id = lastListRequest
        let message = request(id)
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answer(waiting, id, with: .failure(.timedOut))
        }
        defer { deadline.cancel() }
        return try await withCheckedContinuation { continuation in
            self[keyPath: waiting][id] = continuation
            queue.yield(message)
        }.get()
    }

    /// Does nothing if nobody waits any more: the answer came after the deadline.
    private func answer<Item>(
        _ waiting: ReferenceWritableKeyPath<DeviceSession, Waiting<Item>>, _ id: Int32, with result: Result<Page<Item>, FileListError>
    ) {
        self[keyPath: waiting].removeValue(forKey: id)?.resume(returning: result)
    }

    private func listFailed(_ id: Int32, _ error: FileListError) {
        answer(\.fileRequests, id, with: .failure(error))
        answer(\.photoRequests, id, with: .failure(error))
        answer(\.albumRequests, id, with: .failure(error))
        answer(\.conversationRequests, id, with: .failure(error))
        answer(\.textRequests, id, with: .failure(error))
        answer(\.contactRequests, id, with: .failure(error))
        answer(\.callRequests, id, with: .failure(error))
    }

    /// Asks the phone for a small picture of a photo. Needs `run`, and a phone
    /// that has listed its photos. Cancel the task if it is not needed any more.
    ///
    /// - Returns: a JPEG, or `nil` if there is none or it took too long.
    func thumbnail(of photoId: String, timeout: Duration = .seconds(30)) async -> Data? {
        guard !isOver else { return nil }
        lastThumbnailRequest += 1
        let id = lastThumbnailRequest
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerThumbnail(id, with: nil)
        }
        defer { deadline.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Cancelled before it was added.
                guard !Task.isCancelled else { return continuation.resume(returning: nil) }
                thumbnailRequests[id] = continuation
                waitingThumbnails.append(.init(id: id, photo: photoId))
                askForThumbnails()
            }
        } onCancel: {
            Task { @MainActor in self.answerThumbnail(id, with: nil) }
        }
    }

    private func askForThumbnails() {
        while openThumbnails.count < Self.thumbnailsAtOnce, !waitingThumbnails.isEmpty {
            let request = waitingThumbnails.removeFirst()
            openThumbnails.insert(request.id)
            queue.yield(.loadThumbnail(request))
        }
    }

    /// Does nothing if nobody waits any more.
    private func answerThumbnail(_ id: Int32, with jpeg: Data?) {
        waitingThumbnails.removeAll { $0.id == id }
        thumbnailRequests.removeValue(forKey: id)?.resume(returning: jpeg)
    }

    /// The phone makes a few at a time. More would only wait there, where they
    /// can't be cancelled.
    private static let thumbnailsAtOnce = min(8, ThumbnailRequest.maxOpen)

    /// Asks the phone to do something with its notifications, and waits until it
    /// has. Needs `run`, and a phone that has sent a `notificationSync`: an
    /// older one would end the session.
    ///
    /// - Parameter command: makes the message for a request number.
    func perform(timeout: Duration = .seconds(15), _ command: (Int32) -> PeerMessage.Content) async throws(NotificationActionError) {
        guard !isOver else { throw .disconnected }
        lastCommand += 1
        let id = lastCommand
        let message = command(id)
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerCommand(id, with: .failure(.timedOut))
        }
        defer { deadline.cancel() }
        try await withCheckedContinuation { continuation in
            commands[id] = continuation
            request(message)
        }.get()
    }

    /// Asks the phone for a picture of a notification. The same rules as for
    /// `perform`. Ask for each only once at a time.
    func picture(_ id: String, timeout: Duration = .seconds(15)) async throws(NotificationActionError) -> Picture {
        guard !isOver, pictures[id] == nil else { throw .disconnected }
        let deadline = Task {
            try await Task.sleep(for: timeout)
            answerPicture(id, with: .failure(.timedOut))
        }
        defer { deadline.cancel() }
        return try await withCheckedContinuation { continuation in
            pictures[id] = continuation
            request(.loadImage(.init(id: id)))
        }.get()
    }

    private func answerCommand(_ id: Int32, with result: Result<Void, NotificationActionError>) {
        commands.removeValue(forKey: id)?.resume(returning: result)
    }

    private func answerPicture(_ id: String, with result: Result<Picture, NotificationActionError>) {
        pictures.removeValue(forKey: id)?.resume(returning: result)
    }

    private func request(_ message: PeerMessage.Content) {
        guard openRequests < NotificationResult.maxOpen else { return waitingRequests.append(message) }
        openRequests += 1
        queue.yield(message)
    }

    private func requestAnswered() {
        openRequests = max(0, openRequests - 1)
        if !waitingRequests.isEmpty { request(waitingRequests.removeFirst()) }
    }

    /// Asks the phone for a file, and hands its content to `receiver` as it
    /// arrives. Needs `run`. The phone sends one file after the other, so this
    /// can wait for others. At most `FileDownloadRequest.maxOpen` at once.
    ///
    /// Cancelling the task stops the phone too. `receiver` can still get one
    /// last part then, and after an error.
    ///
    /// - Parameters:
    ///   - path: from the top of the phone's storage.
    ///   - offset: where to start, if `receiver` has the first part already.
    ///   - isUrgent: the user waits to see it, so it doesn't wait for other files.
    func download(
        _ path: String, from offset: Int64, isUrgent: Bool = false, to receiver: any FileReceiver
    ) async throws(FileTransferError) {
        try await load(isOffered: false, from: offset, to: receiver) { .init(id: $0, path: path, offset: offset, urgent: isUrgent) }
    }

    /// Asks the phone for one of the files that it offered. See `download`.
    /// - Parameter number: from 1 to the number of offered files.
    func collect(
        _ number: Int32, of offer: Int64, from offset: Int64, to receiver: any FileReceiver
    ) async throws(FileTransferError) {
        try await load(isOffered: true, from: offset, to: receiver) { .init(id: $0, offer: offer, number: number, offset: offset) }
    }

    /// Tells the phone how its offer ended.
    func end(_ offer: OfferEnded) {
        if !isOver { queue.yield(.offerEnded(offer)) }
    }

    private func load(
        isOffered: Bool, from offset: Int64, to receiver: any FileReceiver, _ request: (Int32) -> FileDownloadRequest
    ) async throws(FileTransferError) {
        guard !isOver else { throw .disconnected }
        lastTransfer += 1
        let id = lastTransfer
        let request = request(id)
        try await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                transfers.add(id, from: offset, isOffered: isOffered, to: receiver, continuation)
                queue.yield(.downloadFile(request))
                // Cancelled before it was added.
                if Task.isCancelled { transfers.cancel(id) }
            }
        } onCancel: {
            transfers.cancel(id)
        }.get()
    }

    /// Asks the phone for its screen, and hands the video to `receiver` as it
    /// arrives. Needs `run`, and a phone that has sent `mirrorReady`: an older
    /// one would end the session. The phone's user must allow it first, which
    /// can take a while. A new call ends the last one.
    ///
    /// Cancelling the task stops the phone too. `receiver` can still get one
    /// last frame then.
    ///
    /// - Returns: why there is no video any more.
    func mirror(to receiver: any ScreenReceiver) async -> MirrorEnd {
        guard !isOver else { return .disconnected }
        lastMirror += 1
        let id = lastMirror
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                screen.start(id, to: receiver, continuation)
                // Cancelled before it was added.
                if Task.isCancelled { screen.stop(id) }
            }
        } onCancel: {
            screen.stop(id)
        }
    }

    /// Does something with the screen that `mirror` shows. There is no answer:
    /// the user sees it. Does nothing while no screen is shown. Needs a phone
    /// that has sent `controlState`: an older one would end the session.
    func control(_ input: ControlInput) {
        guard !isOver, let id = screen.shownId else { return }
        for message in input.messages(for: id) { queue.yield(message) }
    }

    /// Offers files to the phone, which collects them if it wants them. Needs
    /// `run`, and a phone that has sent `offerReady`: an older one would end the
    /// session. Only one offer at a time.
    ///
    /// Cancelling the task takes the offer back.
    ///
    /// - Returns: how it ended. After `disconnected`, the same offer can go on in another session.
    func offer(_ files: OfferedFiles) async -> OfferEnd {
        guard !isOver else { return .disconnected }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                offers.start(files, continuation)
                // Cancelled before it was added.
                if Task.isCancelled { offers.withdraw(files.offer.id) }
            }
        } onCancel: {
            offers.withdraw(files.offer.id)
        }
    }

    /// Tells the phone that it is not linked any more, then ends the session.
    /// Works before `run` too, which then sends only this.
    func unlink() {
        queue.yield(.notLinked(.init()))
        queue.finish()
    }
}
