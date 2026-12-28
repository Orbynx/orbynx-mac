import OrbynxProtocol
import SwiftUI

/// The window after the launch animation: the sidebar, and next to it the list
/// of devices, a page of one device, the settings, or the link-a-device screen.
struct HomeView<LinkScreen: View, SettingsScreen: View>: View {
    let devices: [LinkedDevice]
    var storageError: String?
    /// macOS does not let the app look for devices.
    var isNetworkBlocked = false
    @Bindable var navigation: Navigation
    var onRefresh: (_ deviceId: String) -> Void
    /// Gets one page of a folder on a device.
    var onListFiles: (_ deviceId: String, _ path: String, PageRequest) async throws(FileListError) -> Page<FileEntry>
    /// The albums and photos on the devices.
    let photos: PhotoSource
    /// The texts and contacts on the devices.
    let messages: MessageSource
    /// The history of calls and the contacts on the devices.
    let calls: CallSource
    let downloads: DownloadManager
    /// The screens of the devices.
    let mirrors: ScreenMirrors
    let phoneWindows: PhoneWindows
    let canMirror: (_ deviceId: String) -> Bool
    let control: (_ deviceId: String) -> ControlAccess
    let clipboard: ClipboardSync
    /// Whether a device shares its clipboard. `nil` until it says so.
    let sharesClipboard: (_ deviceId: String) -> Bool?
    let onTurnClipboard: (_ on: Bool, _ deviceId: String) -> Void
    /// The notifications of a device.
    let inbox: (_ deviceId: String) -> NotificationInbox?
    /// The calls that a device has now.
    let line: (_ deviceId: String) -> PhoneLine?
    /// Stops trusting a device.
    var onRemove: (_ deviceId: String) throws -> Void
    @ViewBuilder var linkScreen: LinkScreen
    @ViewBuilder var settingsScreen: SettingsScreen

    @AppStorage("orbynx.sidebar-open") private var isSidebarOpen = true
    @State private var fileBrowsers = PerDevice<FileBrowser>()
    @State private var albumBrowsers = PerDevice<AlbumBrowser>()
    @State private var messageBrowsers = PerDevice<MessageBrowser>()
    @State private var callBrowsers = PerDevice<CallBrowser>()

    private var device: LinkedDevice? { devices.first { $0.id == navigation.deviceId } }
    private var page: DevicePage { navigation.page }
    private var isLinking: Bool { navigation.isLinking }

    /// What the content has less room for while the sidebar is open.
    private static var sidebarGrowth: CGFloat { Sidebar.openWidth - Sidebar.closedWidth }

    var body: some View {
        GeometryReader { window in
            ZStack(alignment: .topLeading) {
                // The content is as wide as the window beside the closed
                // sidebar, but its margins leave room for the open one. So
                // opening it only moves the content. Changing its width would
                // lay out every chart again in each frame, which stutters.
                content
                    .safeAreaPadding(.horizontal, Self.sidebarGrowth / 2)
                    .frame(width: max(0, window.size.width - Sidebar.closedWidth), height: window.size.height)
                    .clipped()
                    .offset(x: Sidebar.closedWidth + (isSidebarOpen ? Self.sidebarGrowth / 2 : 0))

                Sidebar(
                    devices: devices, device: device, page: isLinking || navigation.showsSettings ? nil : page, showsSettings: navigation.showsSettings, inbox: device.flatMap { inbox($0.id) },
                    mirror: device.map { mirrors.mirror(of: $0.id) }, line: device.flatMap { line($0.id) }, isOpen: $isSidebarOpen,
                    onOpenDevices: { go { navigation.deviceId = nil } },
                    onSelectDevice: { id in go { navigation.deviceId = id } },
                    onSelectPage: { newPage in go { navigation.page = newPage } },
                    onLinkNewDevice: { setLinking(true) },
                    onOpenSettings: { withAnimation(Self.pageAnimation) { navigation.openSettings() } }
                )
            }
        }
        .animation(Self.pageAnimation, value: device?.id)
        // A device that was linked just now is the one to look at.
        .onChange(of: devices.map(\.id)) { old, new in
            fileBrowsers.keep(only: new)
            albumBrowsers.keep(only: new)
            messageBrowsers.keep(only: new)
            callBrowsers.keep(only: new)
            downloads.keep(only: new)
            phoneWindows.keep(only: new)
            mirrors.keep(only: new)
            clipboard.keep(only: new)
            guard isLinking, let added = new.first(where: { !old.contains($0) }) else { return }
            navigation.showsSettings = false
            navigation.deviceId = added
            navigation.page = .dashboard
        }
    }

    private var content: some View {
        ZStack {
            if isLinking {
                linkScreen
                    .transition(.opacity.combined(with: .offset(x: 40)))
            } else if navigation.showsSettings {
                settingsScreen
                    .transition(.opacity)
            } else if let device {
                Group {
                    if page == .dashboard {
                        DashboardView(
                            device: device, isNetworkBlocked: isNetworkBlocked,
                            onRefresh: { onRefresh(device.id) }, onRemove: { try onRemove(device.id) }
                        )
                    } else if page == .files {
                        FilesView(device: device, browser: browser(of: device.id), downloads: downloads)
                    } else if page == .photos {
                        PhotosView(
                            device: device, browser: albumBrowsers.model(for: device.id) { AlbumBrowser(deviceId: device.id, source: photos) },
                            downloads: downloads
                        )
                    } else if page == .messages {
                        MessagesView(
                            device: device, browser: messageBrowsers.model(for: device.id) { MessageBrowser(deviceId: device.id, source: messages) },
                            source: messages, isInFront: navigation.isInFront
                        )
                    } else if page == .mirroring {
                        MirroringView(
                            device: device, mirror: mirrors.mirror(of: device.id), canMirror: canMirror(device.id), control: control(device.id),
                            isOut: phoneWindows.openIds.contains(device.id),
                            onPopOut: { phoneWindows.popOut(device.id, over: MainWindow.onScreen($0)) },
                            onPutBack: { phoneWindows.putBack(device.id) }
                        )
                    } else if page == .notifications, let inbox = inbox(device.id) {
                        NotificationsView(device: device, inbox: inbox)
                    } else if page == .calls, let line = line(device.id) {
                        CallsView(
                            device: device, browser: callBrowsers.model(for: device.id) { CallBrowser(deviceId: device.id, source: calls) },
                            line: line, messages: messages
                        )
                    } else if page == .clipboard {
                        ClipboardView(device: device, sync: clipboard, access: sharesClipboard(device.id)) { onTurnClipboard($0, device.id) }
                    }
                }
                .id("\(page.id) \(device.id)")
                .transition(.opacity)
            } else {
                DevicesView(
                    devices: devices, storageError: storageError, isNetworkBlocked: isNetworkBlocked,
                    onOpen: { id in
                        go {
                            navigation.deviceId = id
                            navigation.page = .dashboard
                        }
                    },
                    onLinkNewDevice: { setLinking(true) }
                )
                .transition(.opacity.combined(with: .offset(x: -40)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func browser(of id: String) -> FileBrowser {
        fileBrowsers.model(for: id) { [onListFiles] in
            FileBrowser { path, page throws(FileListError) in try await onListFiles(id, path, page) }
        }
    }

    private static var pageAnimation: Animation { .smooth(duration: 0.35) }

    /// Shows something else than the link screen and the settings.
    private func go(_ change: () -> Void) {
        withAnimation(Self.pageAnimation) {
            change()
            (navigation.isLinking, navigation.showsSettings) = (false, false)
        }
    }

    private func setLinking(_ linking: Bool) {
        withAnimation(Self.pageAnimation) { navigation.isLinking = linking }
    }
}

/// One model for each device, so that its page opens where the user left it.
/// Not observed: making one while drawing must not draw again.
private final class PerDevice<Model> {
    private var models: [String: Model] = [:]

    func model(for id: String, make: () -> Model) -> Model {
        if let model = models[id] { return model }
        let model = make()
        models[id] = model
        return model
    }

    /// Forgets what belongs to devices that were removed.
    func keep(only ids: [String]) {
        models = models.filter { ids.contains($0.key) }
    }
}
