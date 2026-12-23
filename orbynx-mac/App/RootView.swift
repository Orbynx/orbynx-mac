import SwiftUI

/// The app's single window: launch animation, then the device list, one
/// device's page or the link-a-device screen.
struct RootView: View {
    private enum Route: Equatable {
        case devices
        /// The page of the linked device with this id.
        case device(String)
        case linkDevice
    }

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
    @State private var route = Route.devices
    @State private var showSplash = true
    @State private var thisMacFingerprint: String?
    @State private var showThemes = false

    private var devices: [LinkedDevice] { connections?.devices ?? deviceStore?.devices ?? [] }

    var body: some View {
        ZStack {
            Theme.canvas.ignoresSafeArea()

            if !showSplash {
                VStack(spacing: 0) {
                    AppHeader(fingerprint: thisMacFingerprint) { showThemes = true }
                    ZStack {
                        switch route {
                        case .devices:
                            DevicesView(
                                devices: devices,
                                storageError: storageError,
                                isNetworkBlocked: discovery?.isBlocked ?? false,
                                onOpen: { navigate(to: .device($0.id)) },
                                onLinkNewDevice: { if pairing != nil { navigate(to: .linkDevice) } }
                            )
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .move(edge: .leading)),
                                    removal: .opacity.combined(with: .offset(x: -40))
                                ))
                        case .device(let id):
                            // From the live list, so the status stays current.
                            if let device = devices.first(where: { $0.id == id }) {
                                DeviceView(
                                    device: device,
                                    onRemove: { try connections?.unlink(id) },
                                    onClose: { navigate(to: .devices) }
                                )
                                    .transition(.asymmetric(
                                        insertion: .opacity.combined(with: .offset(x: 60)),
                                        removal: .opacity.combined(with: .offset(x: 60))
                                    ))
                            } else {
                                // It is no longer linked.
                                Color.clear.onAppear { navigate(to: .devices) }
                            }
                        case .linkDevice:
                            if let pairing, let pairingListener {
                                LinkDeviceView(service: pairing, listener: pairingListener) { navigate(to: .devices) }
                                    .transition(.asymmetric(
                                        insertion: .opacity.combined(with: .offset(x: 60)),
                                        removal: .opacity.combined(with: .offset(x: 60))
                                    ))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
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
        .frame(minWidth: 880, minHeight: 620)
        .preferredColorScheme(.light)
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

    private func navigate(to next: Route) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { route = next }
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
            thisMacFingerprint = identity.fingerprint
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

/// Wordmark on the left; the theme button and this Mac's identity on the right.
private struct AppHeader: View {
    let fingerprint: String?
    var onExploreThemes: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            OrbitMark(size: 26, animated: false)
            Text("Orbynx")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Spacer()
            Button(action: onExploreThemes) {
                HStack(spacing: 6) {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text("Themes")
                        .font(Theme.caption)
                }
            }
            .buttonStyle(SecondaryButtonStyle(height: 26))
            .help("Explore themes")
            .keyboardShortcut("t", modifiers: [.command, .shift])
            if let fingerprint {
                HStack(spacing: 7) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                    Text("This Mac")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink)
                    Text(fingerprint.prefix(8))
                        .font(Theme.mono)
                        .foregroundStyle(Theme.tertiaryInk)
                }
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(Capsule().fill(Theme.subtleSurface))
                .overlay(Capsule().strokeBorder(Theme.hairline))
                .help("Identity fingerprint of this Mac: \(fingerprint)")
            }
        }
        .padding(.leading, 84) // clear the window controls
        .padding(.trailing, 20)
        .frame(height: 52)
    }
}

#Preview {
    RootView()
        .frame(width: 1040, height: 700)
}
