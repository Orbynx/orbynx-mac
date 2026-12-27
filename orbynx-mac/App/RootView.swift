import SwiftUI

/// The content of the app's single window: launch animation, then `HomeView`.
struct RootView: View {
    @Bindable var services: AppServices
    @State private var showThemes = false
    /// The window is in front.
    @Environment(\.appearsActive) private var appearsActive

    private var navigation: Navigation { services.navigation }

    var body: some View {
        ZStack {
            Backdrop().ignoresSafeArea()

            if !services.showsSplash {
                HomeView(
                    devices: services.devices,
                    storageError: services.storageError,
                    isNetworkBlocked: services.isNetworkBlocked,
                    navigation: navigation,
                    onRefresh: { services.connections?.refresh($0) },
                    onListFiles: { id, path, page throws(FileListError) in
                        guard let connections = services.connections else { throw .offline }
                        return try await connections.files(on: id, in: path, page: page)
                    },
                    photos: services.photos,
                    messages: services.messages,
                    calls: services.calls,
                    downloads: services.downloads,
                    mirrors: services.mirrors,
                    phoneWindows: services.phoneWindows,
                    canMirror: { services.connections?.canMirror($0) ?? false },
                    control: services.controlAccess,
                    clipboard: services.clipboard,
                    sharesClipboard: { services.connections?.sharesClipboard($0) },
                    onTurnClipboard: services.turnClipboard,
                    inbox: { services.connections?.inbox(of: $0) },
                    line: { services.connections?.line(of: $0) },
                    onRemove: { try services.connections?.unlink($0) },
                    onExploreThemes: { showThemes = true }
                ) {
                    if let pairing = services.pairing, let pairingListener = services.pairingListener {
                        LinkDeviceView(service: pairing, listener: pairingListener) {
                            withAnimation(.smooth(duration: 0.35)) { navigation.isLinking = false }
                        }
                    } else {
                        NoDevicesView(storageError: services.storageError) {}
                    }
                }
                .transition(.opacity)
            }

            if services.showsSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.55)) { services.showsSplash = false }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.04)))
                .zIndex(1)
            }
        }
        .frame(minWidth: 960, minHeight: 640)
        .preferredColorScheme(Theme.isDark ? .dark : .light)
        .sheet(isPresented: $showThemes) {
            ThemeGalleryView(store: ThemeStore.shared) { showThemes = false }
        }
        .onChange(of: appearsActive, initial: true) { navigation.isInFront = appearsActive }
        .onDisappear { services.windowClosed() }
        .onChange(of: services.pairing?.currentSession?.state) { _, state in
            guard state == .paired, let id = services.pairing?.currentSession?.remoteDeviceId else { return }
            services.connections?.linked(id)
        }
    }
}

#Preview {
    RootView(services: AppServices())
        .frame(width: 1180, height: 800)
}
