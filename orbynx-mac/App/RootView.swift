import SwiftUI

/// The app's single window: launch animation, then the device list or the
/// link-a-device screen.
struct RootView: View {
    private enum Route: Equatable {
        case devices
        case linkDevice
    }

    /// Both are `nil` until the store opens, and stay `nil` if it fails:
    /// pairing is not offered when there is nowhere to store the device.
    @State private var deviceStore: TrustedDeviceStore?
    @State private var pairing: PairingService?
    /// Runs only while the Link New Device screen is open.
    @State private var pairingListener = PairingListener()
    @State private var storageError: String?
    @State private var route = Route.devices
    @State private var showSplash = true
    @State private var thisMacFingerprint: String?
    @State private var showThemes = false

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
                                devices: deviceStore?.devices ?? [],
                                storageError: storageError
                            ) {
                                if pairing != nil { navigate(to: .linkDevice) }
                            }
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .move(edge: .leading)),
                                    removal: .opacity.combined(with: .offset(x: -40))
                                ))
                        case .linkDevice:
                            if let pairing {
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
            loadIdentity()
            openDeviceStore()
        }
    }

    private func navigate(to next: Route) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { route = next }
    }

    private func loadIdentity() {
        // The identity is created on first launch and kept in the Keychain.
        thisMacFingerprint = try? DeviceIdentityManager().loadOrCreateIdentity().fingerprint
    }

    private func openDeviceStore() {
        guard deviceStore == nil else { return }
        do {
            let store = try TrustedDeviceStore.openDefault()
            deviceStore = store
            pairing = PairingService(deviceStore: store)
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
