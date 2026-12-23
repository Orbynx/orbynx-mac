import SwiftUI

/// The app's single window: launch animation, then `HomeView`. Owns the
/// services.
struct RootView: View {
    /// `nil` until the store opens, and if it fails.
    @State private var deviceStore: TrustedDeviceStore?
    /// `nil` unless the store and this Mac's identity both loaded: pairing
    /// needs somewhere to store the device and a key for the QR code.
    @State private var pairing: PairingService?
    /// Runs only while the Link New Device screen is open.
    @State private var pairingListener: PairingListener?
    /// Both run while the window is open, once a device is linked.
    @State private var discovery: DeviceDiscovery?
    @State private var connections: DeviceConnections?
    @State private var storageError: String?
    /// Whether the Link New Device screen is open.
    @State private var isLinking = false
    @State private var showSplash = true
    @State private var showThemes = false

    private var devices: [LinkedDevice] { connections?.devices ?? deviceStore?.devices ?? [] }

    var body: some View {
        ZStack {
            Backdrop().ignoresSafeArea()

            if !showSplash {
                HomeView(
                    devices: devices,
                    storageError: storageError,
                    isNetworkBlocked: discovery?.isBlocked ?? false,
                    isLinking: $isLinking,
                    onRefresh: { connections?.refresh($0) },
                    onListFiles: { id, path, page throws(FileListError) in
                        guard let connections else { throw .offline }
                        return try await connections.files(on: id, in: path, page: page)
                    },
                    onRemove: { try connections?.unlink($0) },
                    onExploreThemes: { showThemes = true }
                ) {
                    if let pairing, let pairingListener {
                        LinkDeviceView(service: pairing, listener: pairingListener) {
                            withAnimation(.smooth(duration: 0.35)) { isLinking = false }
                        }
                    } else {
                        NoDevicesView(storageError: storageError) {}
                    }
                }
                .transition(.opacity)
            }

            if showSplash {
                SplashView {
                    withAnimation(.easeInOut(duration: 0.55)) { showSplash = false }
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
        .task {
            openServices()
            guard let discovery, let connections else { return }
            async let search: Void = discovery.run()
            await connections.run()
            await search
        }
        .onChange(of: pairing?.currentSession?.state) { _, state in
            guard state == .paired, let id = pairing?.currentSession?.remoteDeviceId else { return }
            connections?.linked(id)
        }
    }

    /// If the identity or the store fails to load, the screen says so.
    private func openServices() {
        guard pairing == nil else { return }
        do {
            let store = try TrustedDeviceStore.openDefault()
            deviceStore = store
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
            connections = DeviceConnections(store: store, thisMac: thisMac, endpoints: discovery.endpoints) { publicKey, endpoint in
                try await .initiate(on: TCPConnection(to: endpoint), identity: noiseIdentity, remotePublicKey: publicKey)
            }
            storageError = nil
        } catch {
            storageError = error.localizedDescription
        }
    }
}

#Preview {
    RootView()
        .frame(width: 1180, height: 800)
}
