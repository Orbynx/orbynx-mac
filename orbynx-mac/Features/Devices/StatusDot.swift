import SwiftUI

extension LinkedDevice.Status {
    var title: String {
        switch self {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .offline: "Offline"
        case .removed: "Removed on phone"
        }
    }

    var color: Color {
        switch self {
        case .connected: Theme.success
        case .connecting: Theme.primary
        case .offline: Theme.tertiaryInk
        case .removed: Theme.warning
        }
    }
}

/// A device's status as a dot, which pulses while a session is open. Always
/// next to text that says the same.
struct StatusDot: View {
    let status: LinkedDevice.Status
    /// `nil` uses the status color. For dark backgrounds.
    var color: Color? = nil

    var body: some View {
        ZStack {
            if status == .connected { PulsingRing(color: color ?? status.color) }
            Circle().fill(color ?? status.color).frame(width: 7, height: 7)
                .shadow(color: status == .connected && Theme.isDark ? (color ?? status.color).opacity(0.8) : .clear, radius: 4)
        }
        .frame(width: 7, height: 7)
        .accessibilityHidden(true)
    }
}

/// Its own view, so that it starts whenever a device becomes connected.
private struct PulsingRing: View {
    let color: Color
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(color.opacity(0.35))
            .scaleEffect(pulse ? 2.4 : 1)
            .opacity(pulse ? 0 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
            }
    }
}
