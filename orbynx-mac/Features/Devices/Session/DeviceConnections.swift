import Foundation
import Network
import Observation
import OrbynxProtocol

/// Keeps a session open with every linked phone that is on the network. The
/// only source of a device's status.
///
/// - `DeviceDiscovery` says where a phone might be. Only the handshake, with
///   the key pinned when it was linked, proves who answers.
/// - A device is `connected` only while its session is open.
/// - A phone that says it removed this Mac is left alone until it shows up
///   anew or is linked again. It stays listed until this Mac's user removes it.
@Observable
final class DeviceConnections {
    private var sessions: [String: DeviceSession] = [:]
    /// Phones that just appeared, until the first attempt succeeded or failed.
    private var connecting: Set<String> = []
    /// Phones that said that they removed this Mac.
    private var removedThisMac: Set<String> = []
    /// The last reports of each phone. Kept after it leaves, but never saved.
    private var reports: [String: Reports] = [:]

    /// The connected phones that can show their screen on this Mac.
    private var mirrorable: Set<String> = []
    /// The connected phones that can take files from this Mac.
    private var offerable: Set<String> = []
    /// The connected phones that this Mac can control, and whether their users allow it.
    private var controllable: [String: Bool] = [:]

    /// The connected phones that know the clipboard, and whether their users share it.
    private var clipboardAccess: [String: Bool] = [:]
    /// Whether this Mac's user wants what is copied on a device. If not, the device doesn't send it.
    @ObservationIgnored var wantsClipboard: (_ deviceId: String) -> Bool = { _ in true }
    /// Every text that was copied on a device, also while no page shows it.
    @ObservationIgnored var onCopy: (_ deviceId: String, ClipboardText) -> Void = { _, _ in }
    /// A device wants to send files to this Mac. It asks again after a lost connection.
    @ObservationIgnored var onOffer: (_ deviceId: String, FileOffer) -> Void = { _, _ in }
    /// A device takes back the offer with this id.
    @ObservationIgnored var onOfferWithdrawn: (_ deviceId: String, Int64) -> Void = { _, _ in }
    /// A session with a device ended.
    @ObservationIgnored var onDisconnect: (_ deviceId: String) -> Void = { _ in }

    /// What each connected phone last said about its texts. Not in
    /// `LinkedDevice`, for the same reason as the notifications.
    private var textsStates: [String: TextsState] = [:]
    @ObservationIgnored private var lastTextsRevision = 0

    /// Whether a phone shares its texts, and which state of them this is.
    struct TextsState: Equatable {
        let access: Bool
        /// Different after every change.
        let revision: Int
    }

    /// By device id. Not in `LinkedDevice`: every new notification would draw
    /// everything again that shows a device.
    @ObservationIgnored private var inboxes: [String: NotificationInbox] = [:]
    /// The calls of each device, by its id. Not in `LinkedDevice`, for the same reason.
    @ObservationIgnored private var lines: [String: PhoneLine] = [:]
    /// From the notifications of every device, also while no page shows them.
    @ObservationIgnored var onNews: (_ deviceId: String, NotificationInbox.News) -> Void = { _, _ in }

    /// The task that connects to each phone and holds its session, by device
    /// id. It is cancelled before another one starts, and never during a session.
    @ObservationIgnored private var attempts: [String: Attempt] = [:]

    @ObservationIgnored private let store: TrustedDeviceStore
    @ObservationIgnored private let thisMac: DeviceDescription
    @ObservationIgnored private let sharing: MacSharing
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private let endpoints: (LinkedDevice) -> Set<NWEndpoint>
    @ObservationIgnored private let connect: (_ publicKey: Data, NWEndpoint) async throws -> SecureChannel

    private struct Reports {
        var battery: BatteryStatus?
        var screenTime: ScreenTime?
    }

    private struct Attempt {
        let endpoints: Set<NWEndpoint>
        let task: Task<Void, Never>
    }

    /// - Parameters:
    ///   - sharing: what the phones get when they ask for something of this Mac.
    ///   - retryDelay: how long to wait after a phone could not be reached.
    ///   - endpoints: where the device might be. Observed by `run`.
    ///   - connect: runs the handshake with whoever holds the key at the endpoint.
    init(
        store: TrustedDeviceStore,
        thisMac: DeviceDescription,
        sharing: MacSharing = .nothing,
        retryDelay: Duration = .seconds(20),
        endpoints: @escaping (LinkedDevice) -> Set<NWEndpoint>,
        connect: @escaping (_ publicKey: Data, NWEndpoint) async throws -> SecureChannel
    ) {
        self.store = store
        self.thisMac = thisMac
        self.sharing = sharing
        self.retryDelay = retryDelay
        self.endpoints = endpoints
        self.connect = connect
    }

    /// Every linked device with its live status, for the views.
    var devices: [LinkedDevice] {
        store.devices.map { device in
            var device = device
            if sessions[device.id] != nil {
                device.status = .connected
            } else if connecting.contains(device.id) {
                device.status = .connecting
            } else if removedThisMac.contains(device.id) {
                device.status = .removed
            }
            device.battery = reports[device.id]?.battery
            device.screenTime = reports[device.id]?.screenTime
            return device
        }
    }

    /// Connects to linked phones as they appear, until the task is cancelled.
    /// Then every session ends.
    func run() async {
        defer { stop() }
        for await _ in Observations({ [store, endpoints] in store.devices.map(endpoints) }) {
            if Task.isCancelled { return }
            update()
        }
    }

    /// Tries at once to reach a phone that was linked just now. If it was
    /// linked before, it may have refused this Mac until now.
    func linked(_ id: String) {
        removedThisMac.remove(id)
        if sessions[id] == nil { attempts.removeValue(forKey: id)?.task.cancel() }
        update()
    }

    /// Stops trusting a device, and tells it if it is connected or about to be.
    func unlink(_ id: String) throws(TrustedDeviceStoreError) {
        try store.revoke(deviceId: id)
        removedThisMac.remove(id)
        reports[id] = nil
        textsStates[id] = nil
        mirrorable.remove(id)
        offerable.remove(id)
        controllable[id] = nil
        clipboardAccess[id] = nil
        inboxes.removeValue(forKey: id)?.forget()
        lines.removeValue(forKey: id)?.forget()
        // A running attempt notices by itself, also in the middle of connecting.
        sessions[id]?.unlink()
    }

    /// Asks a connected device for its current battery, screen time and
    /// notifications, and whether its texts changed.
    func refresh(_ id: String) {
        if let session = sessions[id] { subscribe(session, with: id) }
    }

    private func subscribe(_ session: DeviceSession, with id: String) {
        let wantsClipboard = wantsClipboard(id)
        // The device says it again if it is asked for.
        if !wantsClipboard { clipboardAccess[id] = nil }
        session.subscribe(to: Subscribe.allTopics.filter { $0 != .clipboard || wantsClipboard })
    }

    /// Whether the user of a connected device shares its clipboard. `nil` if it
    /// isn't connected or not asked, and for an older phone app.
    func sharesClipboard(_ id: String) -> Bool? { clipboardAccess[id] }

    /// The notifications of a linked device. Always the same one, until the device is removed.
    func inbox(of id: String) -> NotificationInbox {
        if let inbox = inboxes[id] { return inbox }
        let inbox = NotificationInbox()
        inbox.onNews = { [weak self] in self?.onNews(id, $0) }
        inboxes[id] = inbox
        return inbox
    }

    /// The calls of a linked device. Always the same one, until the device is removed.
    func line(of id: String) -> PhoneLine {
        if let line = lines[id] { return line }
        let line = PhoneLine()
        lines[id] = line
        return line
    }

    /// One page of a folder on a connected device. Never saved, like the reports.
    func files(on id: String, in path: String, page: PageRequest) async throws(FileListError) -> Page<FileEntry> {
        guard let session = sessions[id] else { throw .offline }
        return try await session.files(in: path, page: page)
    }

    /// Downloads a file from a connected device. See `DeviceSession.download`.
    func download(
        _ path: String, on id: String, from offset: Int64, isUrgent: Bool = false, to receiver: any FileReceiver
    ) async throws(FileTransferError) {
        guard let session = sessions[id] else { throw .offline }
        try await session.download(path, from: offset, isUrgent: isUrgent, to: receiver)
    }

    /// One page of the albums on a connected device. Never saved.
    func albums(on id: String, page: PageRequest) async throws(FileListError) -> Page<PhotoAlbum> {
        guard let session = sessions[id] else { throw .offline }
        return try await session.albums(page: page)
    }

    /// One page of an album on a connected device, the newest photo first. Never saved.
    func photos(on id: String, in album: String?, page: PageRequest) async throws(FileListError) -> Page<Photo> {
        guard let session = sessions[id] else { throw .offline }
        return try await session.photos(in: album, page: page)
    }

    /// A small picture of a photo. See `DeviceSession.thumbnail`.
    func thumbnail(of photoId: String, on id: String) async -> Data? {
        await sessions[id]?.thumbnail(of: photoId)
    }

    /// Whether a device is connected and can show its screen. An older phone app can't.
    func canMirror(_ id: String) -> Bool { mirrorable.contains(id) }

    /// Shows the screen of a connected device. See `DeviceSession.mirror`.
    func mirror(_ id: String, to receiver: any ScreenReceiver) async -> MirrorEnd {
        guard mirrorable.contains(id), let session = sessions[id] else { return .offline }
        return await session.mirror(to: receiver)
    }

    /// Whether a device is connected and can take files from this Mac. An older phone app can't.
    func canOffer(_ id: String) -> Bool { offerable.contains(id) }

    /// Offers files to a connected device. See `DeviceSession.offer`.
    func offer(_ files: OfferedFiles, to id: String) async -> OfferEnd {
        guard offerable.contains(id), let session = sessions[id] else { return .offline }
        return await session.offer(files)
    }

    /// Loads one of the files that a connected device offered. See `DeviceSession.collect`.
    func collect(
        _ number: Int32, of offer: Int64, from offset: Int64, on id: String, to receiver: any FileReceiver
    ) async throws(FileTransferError) {
        guard let session = sessions[id] else { throw .offline }
        try await session.collect(number, of: offer, from: offset, to: receiver)
    }

    /// Tells a device how its offer ended, if it is connected.
    func end(_ offer: OfferEnded, on id: String) { sessions[id]?.end(offer) }

    /// Whether the user of a connected device allows this Mac to control it.
    /// `nil` if it isn't connected, and for an older phone app.
    func allowsControl(_ id: String) -> Bool? { controllable[id] }

    /// Touches, types or presses a button on a device whose screen is shown. See `DeviceSession.control`.
    func control(_ id: String, _ input: ControlInput) {
        if controllable[id] == true { sessions[id]?.control(input) }
    }

    /// `nil` while the device isn't connected, and for a phone app that doesn't
    /// know texts. Then nothing about texts may be asked.
    func textsState(of id: String) -> TextsState? { textsStates[id] }

    /// One page of the conversations on a connected device. Never saved. See `DeviceSession.conversations`.
    func conversations(on id: String, matching query: String?, page: PageRequest) async throws(FileListError) -> Page<Conversation> {
        try await textsSession(id).conversations(matching: query, page: page)
    }

    /// One page of a conversation on a connected device. Never saved.
    func texts(on id: String, in conversation: Conversation.ID, page: PageRequest) async throws(FileListError) -> Page<TextMessage> {
        try await textsSession(id).texts(in: conversation, page: page)
    }

    /// One page of the contacts on a connected device. Never saved.
    func contacts(on id: String, matching query: String?, page: PageRequest) async throws(FileListError) -> Page<PhoneContact> {
        // Each of the two shows that the phone knows contacts.
        guard textsStates[id] != nil || lines[id]?.access != nil, let session = sessions[id] else { throw .offline }
        return try await session.contacts(matching: query, page: page)
    }

    /// One page of the history of calls on a connected device. Never saved. See `DeviceSession.calls`.
    func calls(on id: String, matching query: String?, missed: Bool, page: PageRequest) async throws(FileListError) -> Page<CallRecord> {
        // An older phone would end the session when it is asked for them.
        guard lines[id]?.access != nil, let session = sessions[id] else { throw .offline }
        return try await session.calls(matching: query, missed: missed, page: page)
    }

    /// Tells a connected device what its user has read on this Mac. See `DeviceSession.markRead`.
    func markRead(_ conversation: Conversation.ID, upTo text: TextMessage.ID, on id: String) {
        guard textsStates[id] != nil else { return }
        sessions[id]?.markRead(conversation, upTo: text)
    }

    /// Has a connected device send a text. See `DeviceSession.send`.
    func send(_ text: String, to number: String, from id: String) async throws(TextSendError) -> Conversation.ID? {
        guard textsStates[id] != nil, let session = sessions[id] else { throw .offline }
        return try await session.send(text, to: number)
    }

    /// An older phone would end the session when it is asked for texts.
    private func textsSession(_ id: String) throws(FileListError) -> DeviceSession {
        guard textsStates[id] != nil, let session = sessions[id] else { throw .offline }
        return session
    }

    /// The open session of each connected device, by device id.
    var openSessions: [String: UUID] { sessions.mapValues(\.id) }

    // MARK: - Private

    /// Starts over with each phone whose endpoints changed.
    private func update() {
        for device in store.devices {
            let found = endpoints(device)
            // An open session outlives its Bonjour entry, which can come and go.
            guard sessions[device.id] == nil, attempts[device.id]?.endpoints != found else { continue }
            attempts[device.id]?.task.cancel()
            attempts[device.id] = nil
            connecting.remove(device.id)
            if found.isEmpty { continue }
            connecting.insert(device.id)
            attempts[device.id] = Attempt(endpoints: found, task: Task { [weak self] in
                await self?.keepConnected(device.id, at: found)
            })
        }
    }

    private func stop() {
        for attempt in attempts.values { attempt.task.cancel() }
        attempts = [:]
        sessions = [:]
        textsStates = [:]
        mirrorable = []
        offerable = []
        controllable = [:]
        clipboardAccess = [:]
        connecting = []
    }

    private func keepConnected(_ id: String, at endpoints: Set<NWEndpoint>) async {
        while !Task.isCancelled, let device = try? store.device(id: id) {
            var pause = retryDelay
            var isRefused = false
            do {
                let session = try await openSession(with: device, at: endpoints)
                pause = min(pause, .seconds(1))
                try await hold(session, with: id)
            } catch DeviceSession.Failure.notLinked {
                isRefused = true
            } catch {
                // It left, or it is not the linked phone.
            }
            // Whoever cancelled this has set the status already.
            guard !Task.isCancelled else { return }
            connecting.remove(id)
            if isRefused { removedThisMac.insert(id) }
            // The endpoints may have changed during the session. Then this cancels us.
            update()
            if isRefused { return }
            try? await Task.sleep(for: pause)
        }
        if !Task.isCancelled { attempts[id] = nil } // It was removed.
    }

    private func openSession(with device: LinkedDevice, at endpoints: Set<NWEndpoint>) async throws -> DeviceSession {
        let publicKey = try store.publicKey(of: device.id)
        let channel = try await firstChannel(publicKey, at: endpoints)
        return try await .open(on: channel, with: device, thisMac: thisMac)
    }

    /// Tries every endpoint at once, because a stale one never answers. Only
    /// the first channel is used: the phone keeps one session for each Mac, so
    /// greeting it on a second one would end the first.
    private func firstChannel(_ publicKey: Data, at endpoints: Set<NWEndpoint>) async throws -> SecureChannel {
        try await withThrowingTaskGroup(of: SecureChannel.self) { group in
            for endpoint in endpoints {
                group.addTask { [connect] in try await connect(publicKey, endpoint) }
            }
            var first: SecureChannel?
            var failure: Error = NetworkError.timedOut
            while let result = await group.nextResult() {
                switch result {
                case .success(let channel) where first == nil:
                    first = channel
                    group.cancelAll()
                case .success(let channel):
                    channel.close()
                case .failure(let error):
                    failure = error
                }
            }
            guard let first else { throw failure }
            return first
        }
    }

    private func hold(_ session: DeviceSession, with id: String) async throws {
        // The user may have removed it while it connected.
        if (try? store.device(id: id)) == nil { session.unlink() }
        // Not if this was cancelled meanwhile: another attempt may be running. `run` closes the session.
        if !Task.isCancelled {
            sessions[id] = session
            connecting.remove(id)
            removedThisMac.remove(id)
            // The session works without this. Saving fails only if the disk does, and pairing reports that.
            try? store.recordConnection(deviceId: id, details: session.phone)
            inbox(of: id).connected(session)
            line(of: id).connected(session)
            subscribe(session, with: id)
        }
        defer {
            inboxes[id]?.disconnected(session)
            lines[id]?.disconnected(session)
            if sessions[id] === session {
                sessions[id] = nil
                textsStates[id] = nil
                mirrorable.remove(id)
                offerable.remove(id)
                controllable[id] = nil
                clipboardAccess[id] = nil
                onDisconnect(id)
                // When it was last there. It may be removed by now.
                try? store.recordConnection(deviceId: id)
            }
        }
        try await session.run(sharing: sharing) { [weak self] report in
            // Not if it was removed, or replaced by a new session, meanwhile.
            guard let self, sessions[id] === session, store.devices.contains(where: { $0.id == id }) else { return }
            switch report {
            case .battery(let status): reports[id, default: Reports()].battery = status
            case .screenTime(let screenTime): reports[id, default: Reports()].screenTime = screenTime
            case .mirrorReady: mirrorable.insert(id)
            case .offerReady: offerable.insert(id)
            case .offered(let offer): onOffer(id, offer)
            case .offerWithdrawn(let offer): onOfferWithdrawn(id, offer)
            case .control(let access): controllable[id] = access
            case .clipboard(let access): clipboardAccess[id] = access
            case .copied(let text): onCopy(id, text)
            case .calls(let state): line(of: id).update(state)
            case .notificationSync(let sync): inbox(of: id).sync(sync)
            case .notificationPosted(let notification): inbox(of: id).post(notification)
            case .notificationsRemoved(let ids): inbox(of: id).remove(ids)
            case .textsChanged(let change):
                lastTextsRevision += 1
                textsStates[id] = TextsState(access: change.access, revision: lastTextsRevision)
            }
        }
    }
}
