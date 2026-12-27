import SwiftUI

/// The screen of the drawn phone: the real one's while mirroring is on, and
/// otherwise the way to start it. For the page and for the phone's own window.
struct PhoneScreen: View {
    let device: LinkedDevice
    let mirror: ScreenMirror
    /// The phone's app can show its screen.
    let canMirror: Bool
    let metrics: PhoneMetrics

    /// Connected for a while, and the phone still hasn't said that it can.
    @State private var isTooOld = false

    private var isConnected: Bool { device.status == .connected }

    var body: some View {
        ZStack {
            if mirror.isLive {
                ScreenView(display: mirror.display)
                    .transition(.opacity)
                    .accessibilityElement()
                    .accessibilityLabel("The screen of \(device.name)")
                    .accessibilityAddTraits(.isImage)
            } else {
                StandbyScreen(metrics: metrics) { standby }
                    .transition(.opacity)
            }
        }
        .background(.black)
        .animation(.smooth(duration: 0.35), value: mirror.state)
        .task(id: isConnected && !canMirror) {
            isTooOld = false
            guard isConnected, !canMirror else { return }
            // The phone says it right after it connected.
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { isTooOld = true }
        }
    }

    @ViewBuilder private var standby: some View {
        switch mirror.state {
        case .waiting:
            StandbyMessage(
                symbol: "hand.tap", title: "Allow it on your phone",
                detail: "Tap Orbynx's notification on \(device.name), and then share the whole screen.", isWaiting: true
            ) {
                Button("Cancel", action: mirror.stop)
                    .buttonStyle(GlassButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        case .ended(let end) where isConnected && canMirror:
            if let notice = MirrorNotice(end, phone: device.name) {
                StandbyMessage(symbol: notice.symbol, title: notice.title, detail: notice.detail) { startButton("Try Again") }
            }
        default:
            if !isConnected {
                StandbyMessage(
                    symbol: "wifi.slash", title: device.status == .connecting ? "Connecting" : "\(device.name) isn't connected",
                    detail: "Mirroring is ready once the phone is on the same network."
                ) {}
            } else if isTooOld {
                StandbyMessage(
                    symbol: "arrow.down.app", title: "Update Orbynx on your phone", detail: "The app on \(device.name) can't show its screen yet."
                ) {}
            } else {
                StandbyClock { startButton("Start Mirroring") }
            }
        }
    }

    private func startButton(_ title: String) -> some View {
        Button(action: mirror.start) { Label(title, systemImage: "play.fill") }
            .buttonStyle(GlassButtonStyle(isProminent: true))
            .keyboardShortcut(.defaultAction)
            .disabled(!canMirror)
    }
}
