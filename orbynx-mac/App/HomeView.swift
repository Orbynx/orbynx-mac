import SwiftUI

/// The window after the launch animation: the sidebar, and next to it the list
/// of devices, a page of one device, or the link-a-device screen.
struct HomeView<LinkScreen: View>: View {
    let devices: [LinkedDevice]
    var storageError: String?
    /// macOS does not let the app look for devices.
    var isNetworkBlocked = false
    @Binding var isLinking: Bool
    var onRefresh: (_ deviceId: String) -> Void
    /// Stops trusting a device.
    var onRemove: (_ deviceId: String) throws -> Void
    var onExploreThemes: () -> Void
    @ViewBuilder var linkScreen: LinkScreen

    @AppStorage("orbynx.sidebar-open") private var isSidebarOpen = true
    /// The device being shown. `nil`, or a device that is gone, shows the list.
    @State var openDeviceId: String?
    @State var page = DevicePage.dashboard

    private var device: LinkedDevice? { devices.first { $0.id == openDeviceId } }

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
                    devices: devices, device: device, page: isLinking ? nil : page, isOpen: $isSidebarOpen,
                    onOpenDevices: { go { openDeviceId = nil } },
                    onSelectDevice: { id in go { openDeviceId = id } },
                    onSelectPage: { newPage in go { page = newPage } },
                    onLinkNewDevice: { setLinking(true) },
                    onExploreThemes: onExploreThemes
                )
            }
        }
        .animation(Self.pageAnimation, value: device?.id)
        // A device that was linked just now is the one to look at.
        .onChange(of: devices.map(\.id)) { old, new in
            guard isLinking, let added = new.first(where: { !old.contains($0) }) else { return }
            openDeviceId = added
            page = .dashboard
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
                            openDeviceId = id
                            page = .dashboard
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
            isLinking = false
        }
    }

    private func setLinking(_ linking: Bool) {
        withAnimation(Self.pageAnimation) { isLinking = linking }
    }
}
