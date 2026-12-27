import SwiftUI

/// The Mirroring page of one linked device: a phone that shows the real one's
/// screen while mirroring is on.
struct MirroringView: View {
    let device: LinkedDevice
    let mirror: ScreenMirror
    /// The phone's app can show its screen.
    let canMirror: Bool
    var control = ControlAccess.unsupported
    /// The phone is in its own window now.
    var isOut = false
    /// Gets the frame of the drawn phone in this window.
    var onPopOut: (CGRect) -> Void = { _ in }
    var onPutBack: () -> Void = {}

    @State private var appeared = false
    /// Where the drawn phone is in the window.
    @State private var phoneFrame = CGRect.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 24)
                .padding(.top, 24)
                .padding(.bottom, 6)
                .entrance(appeared, delay: 0)
            GeometryReader { space in
                let metrics = PhoneMetrics(shape: mirror.shape, fitting: CGSize(
                    // The rail on one side, and as much on the other, so that the phone stays in the middle.
                    width: space.size.width - 2 * (MirrorRail.width + Self.gap), height: min(space.size.height, Self.maxHeight)
                ))
                PhoneFrame(shape: mirror.shape, metrics: metrics, isLit: mirror.isLive && !isOut, onKey: isOut ? nil : mirror.keys(control)) { screen(metrics) }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { phoneFrame = $0 }
                    .overlay(alignment: .topTrailing) { rail(next: metrics) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.82), value: mirror.shape)
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)
            .padding(.bottom, 34)
            .entrance(appeared, delay: 0.08)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.35), value: mirror.state)
        .onAppear { appeared = true }
        .animation(.smooth(duration: 0.3), value: isOut)
    }

    private var subtitle: String {
        guard mirror.isLive else { return "The screen of \(device.name) on this Mac" }
        return control.hint(phone: device.name) ?? "Live from \(device.name). Click, scroll and type as you do on the phone."
    }

    private static let gap: CGFloat = 22
    /// Larger than this, a phone no longer looks like one.
    private static let maxHeight: CGFloat = 940

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Mirroring")
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.ink)
                Text(subtitle)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .contentTransition(.opacity)
                    .lineLimit(2, reservesSpace: false)
            }
            Spacer(minLength: 12)
            Button { if isOut { onPutBack() } else { onPopOut(phoneFrame) } } label: {
                Label(isOut ? "Put Back" : "Pop Out", systemImage: isOut ? "pip.exit" : "pip.enter")
            }
            .buttonStyle(SecondaryButtonStyle())
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .help(isOut ? "Show the phone here again (⇧⌘P)" : "Show the phone in its own window, in front of other apps (⇧⌘P)")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The video has one place at a time.
    @ViewBuilder private func screen(_ metrics: PhoneMetrics) -> some View {
        if isOut {
            StandbyScreen(metrics: metrics) {
                StandbyMessage(symbol: "pip", title: "In its own window", detail: "Drag \(device.name) wherever you like. It stays in front of your other apps.") {
                    Button(action: onPutBack) { Label("Put Back", systemImage: "pip.exit") }.buttonStyle(GlassButtonStyle(isProminent: true))
                }
            }
            .transition(.opacity)
        } else {
            PhoneScreen(device: device, mirror: mirror, canMirror: canMirror, control: control, metrics: metrics).transition(.opacity)
        }
    }

    // MARK: - Rail

    @ViewBuilder private func rail(next metrics: PhoneMetrics) -> some View {
        if !isOut, case .live(let since) = mirror.state {
            MirrorRail(since: since, onStop: mirror.stop, control: control, phone: device.name, onKey: { mirror.keys(control)?($0) })
                .offset(x: MirrorRail.width + Self.gap, y: metrics.bodySize.height * 0.06)
                .transition(.opacity.combined(with: .offset(x: reduceMotion ? 0 : -18)))
        }
    }
}
