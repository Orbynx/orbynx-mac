import SwiftUI

/// The window after the launch animation: the sidebar, and next to it the list
/// of devices, a page of one device, or the link-a-device screen.
struct HomeView<LinkScreen: View>: View {
    let devices: [LinkedDevice]
    var storageError: String?
    /// macOS does not let the app look for devices.
    var isNetworkBlocked = false
    @Bindable var navigation: Navigation
    var onRefresh: (_ deviceId: String) -> Void
    /// Gets one page of a folder on a device.
    var onListFiles: (_ deviceId: String, _ path: String, PageRequest) async throws(FileListError) -> Page<FileEntry>
    let downloads: DownloadManager
    /// The notifications of a device.
    let inbox: (_ deviceId: String) -> NotificationInbox?
    /// Stops trusting a device.
    var onRemove: (_ deviceId: String) throws -> Void
    var onExploreThemes: () -> Void
    @ViewBuilder var linkScreen: LinkScreen

    @AppStorage("orbynx.sidebar-open") private var isSidebarOpen = true
    @State private var fileBrowsers = FileBrowsers()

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
                    devices: devices, device: device, page: isLinking ? nil : page, inbox: device.flatMap { inbox($0.id) }, isOpen: $isSidebarOpen,
                    onOpenDevices: { go { navigation.deviceId = nil } },
                    onSelectDevice: { id in go { navigation.deviceId = id } },
                    onSelectPage: { newPage in go { navigation.page = newPage } },
                    onLinkNewDevice: { setLinking(true) },
                    onExploreThemes: onExploreThemes
                )
            }
        }
        .animation(Self.pageAnimation, value: device?.id)
        // A device that was linked just now is the one to look at.
        .onChange(of: devices.map(\.id)) { old, new in
            fileBrowsers.keep(only: new)
            downloads.keep(only: new)
            guard isLinking, let added = new.first(where: { !old.contains($0) }) else { return }
            navigation.deviceId = added
            navigation.page = .dashboard
        }
    }

    private var content: some View {
        ZStack {
            if isLinking {
                linkScreen
                    .transition(.opacity.combined(with: .offset(x: 40)))
            } else if let device {
                Group {
                    if page == .dashboard {
                        DashboardView(
                            device: device, isNetworkBlocked: isNetworkBlocked,
                            onRefresh: { onRefresh(device.id) }, onRemove: { try onRemove(device.id) }
                        )
                    } else if page == .files {
                        FilesView(device: device, browser: fileBrowsers.browser(for: device.id, list: onListFiles), downloads: downloads)
                    } else if page == .notifications, let inbox = inbox(device.id) {
                        NotificationsView(device: device, inbox: inbox)
                    } else {
                        PlannedPageView(page: page)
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

    private static var pageAnimation: Animation { .smooth(duration: 0.35) }

    /// Shows something else than the link screen.
    private func go(_ change: () -> Void) {
        withAnimation(Self.pageAnimation) {
            change()
            navigation.isLinking = false
        }
    }

    private func setLinking(_ linking: Bool) {
        withAnimation(Self.pageAnimation) { navigation.isLinking = linking }
    }
}

/// One browser for each device, so that its page opens where the user left it.
/// Not observed: making one while drawing must not draw again.
private final class FileBrowsers {
    private var browsers: [String: FileBrowser] = [:]

    func browser(
        for id: String, list: @escaping (String, String, PageRequest) async throws(FileListError) -> Page<FileEntry>
    ) -> FileBrowser {
        if let browser = browsers[id] { return browser }
        let browser = FileBrowser { path, page throws(FileListError) in try await list(id, path, page) }
        browsers[id] = browser
        return browser
    }

    /// Forgets the files of devices that were removed.
    func keep(only ids: [String]) {
        browsers = browsers.filter { ids.contains($0.key) }
    }
}
