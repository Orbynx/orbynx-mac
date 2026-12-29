import Foundation
import Observation
import OrbynxProtocol

/// Everything that goes on without a window: the sessions with the phones,
/// downloads and banners. It runs from launch until the app quits.
@Observable
final class AppServices {
    /// `nil` until the store opens, and if it fails.
    private var store: TrustedDeviceStore?
    /// `nil` unless the store and this Mac's identity both loaded: pairing
    /// needs somewhere to store the device and a key for the QR code.
    private(set) var pairing: PairingService?
    /// Runs only while the Link New Device screen is open.
    private(set) var pairingListener: PairingListener?
    private(set) var connections: DeviceConnections?
    private var discovery: DeviceDiscovery?
    private(set) var storageError: String?

    /// Keeps its list while a phone is away.
    let downloads = DownloadManager()
    /// What the phones send to this Mac.
    let received = ReceivedFiles()
    let navigation = Navigation()
    /// What this Mac's user lets the phones see and download.
    let sharedFolders = SharedFolders()
    /// What is copied on the connected devices.
    let clipboard = ClipboardSync()
    /// The screens of the connected devices.
    @ObservationIgnored private(set) lazy var mirrors = ScreenMirrors { [weak self] id, receiver in
        await self?.connections?.mirror(id, to: receiver) ?? .offline
    } onInput: { [weak self] id, input in
        self?.connections?.control(id, input)
    }
    /// The phones that the user took out of the window.
    @ObservationIgnored private(set) lazy var phoneWindows = PhoneWindows(
        mirrors: mirrors, device: { [weak self] id in self?.devices.first { $0.id == id } },
        canMirror: { [weak self] in self?.connections?.canMirror($0) ?? false },
        control: { [weak self] in self?.controlAccess(of: $0) ?? .unsupported },
        onPutBack: { [weak self] id in
            self?.navigation.openMirroring(of: id)
            self?.showWindow()
        }
    )
    /// Calls, while the user isn't looking at their page. It needs no window.
    @ObservationIgnored private(set) var callPanel: CallPanel?
    /// The files that the user collects for a phone. It needs no window.
    @ObservationIgnored private(set) lazy var box: SendBox = {
        let box = SendBox(source: OfferSource(
            devices: { [weak self] in self?.devices ?? [] },
            session: { [weak self] id in
                guard let connections = self?.connections, connections.canOffer(id) else { return nil }
                return connections.openSessions[id]
            },
            offer: { [weak self] in await self?.connections?.offer($0, to: $1) ?? .offline }
        ))
        box.onProblem = { [weak self] in self?.openBox() }
        return box
    }()
    @ObservationIgnored private(set) lazy var boxPanel = SendBoxPanel(box: box, received: received) { [weak self] in self?.showWindow() }
    /// Where the icon in the menu bar is. The box opens under it. `nil` if it isn't there.
    @ObservationIgnored var iconFrame: () -> CGRect? = { nil }
    /// The launch animation is shown once, not each time the window opens.
    var showsSplash = true

    @ObservationIgnored private(set) var banners: BannerCenter?
    /// Opens the window, or brings it to the front. `MyApp` sets it.
    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored private var wakefulness: (any NSObjectProtocol)?

    func openBox() { boxPanel.open(under: iconFrame()) }

    /// Puts files in the send box and shows it.
    func collect(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            await box.add(urls)
            // If these files started Orbynx, its icon isn't in the menu bar yet.
            for _ in 0..<10 where iconFrame() == nil { try? await Task.sleep(for: .milliseconds(50)) }
            openBox()
        }
    }

    /// Stops trusting a device, and the files on their way to or from it.
    func unlink(_ id: String) throws {
        try connections?.unlink(id)
        box.forget(id)
        received.forget(id)
        banners?.removeFiles(of: id)
    }

    func turnClipboard(_ on: Bool, for id: String) {
        clipboard.turn(on, for: id)
        // Asks for the clipboard, or no longer.
        connections?.refresh(id)
    }

    func controlAccess(of id: String) -> ControlAccess {
        switch connections?.allowsControl(id) {
        case nil: .unsupported
        case false?: .notAllowed
        case true?: .allowed
        }
    }

    var devices: [LinkedDevice] { connections?.devices ?? store?.devices ?? [] }
    /// The albums and photos on the connected devices.
    var photos: PhotoSource {
        PhotoSource(
            albums: { [weak self] id, page throws(FileListError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.albums(on: id, page: page)
            },
            list: { [weak self] id, album, page throws(FileListError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.photos(on: id, in: album, page: page)
            },
            thumbnail: { [weak self] id, photo in await self?.connections?.thumbnail(of: photo, on: id) },
            fetch: { [weak self] id, path, receiver throws(FileTransferError) in
                guard let connections = self?.connections else { throw .offline }
                try await connections.download(path, on: id, from: 0, isUrgent: true, to: receiver)
            }
        )
    }
    /// The texts and contacts on the connected devices.
    var messages: MessageSource {
        MessageSource(
            state: { [weak self] in self?.connections?.textsState(of: $0) },
            conversations: { [weak self] id, query, page throws(FileListError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.conversations(on: id, matching: query, page: page)
            },
            texts: { [weak self] id, conversation, page throws(FileListError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.texts(on: id, in: conversation, page: page)
            },
            contacts: { [weak self] id, query, page throws(FileListError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.contacts(on: id, matching: query, page: page)
            },
            markRead: { [weak self] in self?.connections?.markRead($1, upTo: $2, on: $0) },
            send: { [weak self] id, text, number throws(TextSendError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.send(text, to: number, from: id)
            }
        )
    }
    /// The history of calls and the contacts on the connected devices.
    var calls: CallSource {
        CallSource(
            history: { [weak self] id, query, missed, page throws(FileListError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.calls(on: id, matching: query, missed: missed, page: page)
            },
            contacts: { [weak self] id, query, page throws(FileListError) in
                guard let connections = self?.connections else { throw .offline }
                return try await connections.contacts(on: id, matching: query, page: page)
            }
        )
    }
    /// macOS does not let the app look for devices.
    var isNetworkBlocked: Bool { discovery?.isBlocked ?? false }

    /// Does nothing if they run already. After a failure, it tries again.
    func start() {
        guard connections == nil else { return }
        do {
            let store = try TrustedDeviceStore.openDefault()
            self.store = store
            // Created on first launch and kept in the Keychain.
            let identities = DeviceIdentityManager()
            let identity = try identities.loadOrCreateIdentity()
            let service = PairingService(deviceStore: store, localPublicKey: identity.publicKeyData)
            let noiseIdentity = try identities.noiseIdentity()
            let thisMac = DeviceDescription.thisMac()
            let exchange = PairingExchange(service: service, identity: noiseIdentity, thisMac: thisMac)
            pairingListener = PairingListener(handle: exchange.run)
            pairing = service
            let discovery = DeviceDiscovery(store: store)
            self.discovery = discovery
            let connections = DeviceConnections(store: store, thisMac: thisMac, sharing: .chosen(in: sharedFolders), endpoints: discovery.endpoints) { publicKey, endpoint in
                try await .initiate(on: TCPConnection(to: endpoint), identity: noiseIdentity, remotePublicKey: publicKey)
            }
            self.connections = connections
            storageError = nil
            run(discovery, connections)
        } catch {
            storageError = error.localizedDescription
        }
    }

    /// The window was closed. Nobody can compare the codes any more, and no
    /// phone may connect without the user seeing it. Nobody sees a phone's
    /// screen either, unless it has its own window.
    func windowClosed() {
        navigation.isInFront = false
        navigation.isLinking = false
        pairing?.cancelPairing()
        pairingListener?.stop()
        mirrors.stopAll(except: phoneWindows.openIds)
    }

    /// The app quits.
    func stop() async {
        downloads.discardUnfinished()
        received.discardUnfinished()
        await banners?.removeAll()
    }

    private func run(_ discovery: DeviceDiscovery, _ connections: DeviceConnections) {
        let banners = BannerCenter(
            system: SystemBanners(), connections: connections, watchedDeviceId: { [navigation] in navigation.watchedDeviceId },
            onOpen: { [weak self] id in
                self?.navigation.openNotifications(of: id)
                self?.showWindow()
            }
        )
        self.banners = banners
        received.use(IncomingSource(
            fetch: { id, offer, number, offset, receiver throws(FileTransferError) in
                try await connections.collect(number, of: offer, from: offset, on: id, to: receiver)
            },
            end: { id, end in connections.end(end, on: id) }
        ))
        received.onStart = { banners.expectFiles() }
        received.onEnd = { [received] group in
            banners.filesEnded(group.headline, group.statusText, from: group.deviceId) { received.reveal(group) }
        }
        connections.onOffer = { [received] id, offer in
            if let device = connections.devices.first(where: { $0.id == id }) { received.offered(offer, by: device) }
        }
        connections.onOfferWithdrawn = { [received] id, offer in received.withdrawn(offer, by: id) }
        connections.wantsClipboard = clipboard.isOn
        connections.onCopy = { [clipboard] id, text in clipboard.received(text, from: id) }
        connections.onDisconnect = clipboard.disconnected
        let callPanel = CallPanel(source: .init(
            devices: { connections.devices }, line: connections.line, watchedDeviceId: { [navigation] in navigation.watchedCallsId },
            canText: { connections.textsState(of: $0)?.access == true },
            onOpen: { [weak self] id in
                self?.navigation.openCalls(of: id)
                self?.showWindow()
            }
        ))
        self.callPanel = callPanel
        Task { await discovery.run() }
        Task { await connections.run() }
        Task { await banners.run() }
        Task { await callPanel.run() }
        Task {
            await downloads.run(from: DownloadSource(
                sessions: { connections.openSessions },
                list: { id, path, page throws(FileListError) in try await connections.files(on: id, in: path, page: page) },
                fetch: { id, path, offset, receiver throws(FileTransferError) in
                    try await connections.download(path, on: id, from: offset, to: receiver)
                }
            ))
        }
        Task { [weak self] in
            for await isConnected in Observations({ !connections.openSessions.isEmpty }) { self?.stayAwake(isConnected) }
        }
    }

    /// Without a window, macOS slows an app down (App Nap), and the phone would
    /// miss the heartbeat. The Mac itself may still go to sleep.
    private func stayAwake(_ isNeeded: Bool) {
        if isNeeded, wakefulness == nil {
            wakefulness = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Connected to a phone")
        } else if !isNeeded, let activity = wakefulness {
            ProcessInfo.processInfo.endActivity(activity)
            wakefulness = nil
        }
    }
}
