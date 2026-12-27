import SwiftUI

/// The content of a phone's own window. Only the handle at the top of the phone
/// moves the window: dragging on the screen is for the phone. The handle and the
/// controls appear while the pointer is there.
struct FloatingPhone: View {
    let window: PhoneWindow
    let device: () -> LinkedDevice?
    let canMirror: () -> Bool
    let control: () -> ControlAccess
    let onPutBack: () -> Void
    let onClose: () -> Void

    @State private var showsControls = false
    @State private var hiding: Task<Void, Never>?
    /// While the user changes the size.
    @State private var resizeCorner: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    private var mirror: ScreenMirror { window.mirror }
    private var hasControls: Bool { showsControls || isVoiceOverOn }

    var body: some View {
        if let device = device() {
            let metrics = window.metrics
            PhoneFrame(shape: mirror.shape, metrics: metrics, isFloating: true, onKey: mirror.keys(control())) {
                PhoneScreen(device: device, mirror: mirror, canMirror: canMirror(), control: control(), metrics: metrics)
            }
            .overlay { handle(metrics) }
            .overlay(alignment: .bottomTrailing) { if hasControls { grip } }
            .onHover(perform: hover)
            .overlay(alignment: window.hasControlsOnLeft ? .leading : .trailing) {
                if hasControls {
                    controls(device.name)
                        .onHover(perform: hover)
                        .offset(x: (MirrorRail.width + 10) * (window.hasControlsOnLeft ? -1 : 1))
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion || resizeCorner != nil ? nil : .spring(response: 0.5, dampingFraction: 0.82), value: mirror.shape)
            .allowsWindowActivationEvents(true)
            .animation(.easeOut(duration: 0.18), value: hasControls)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: mirror.shape) { window.keepVisible() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in window.keepVisible() }
            .environment(\.colorScheme, Theme.isDark ? .dark : .light)
        }
    }

    /// The window moves along, so the gesture's own coordinates can't be used.
    private func handle(_ metrics: PhoneMetrics) -> some View {
        let zone = PhoneWindowLayout.handleZone(mirror.shape, metrics)
        return Color.clear
            .overlay(alignment: .top) {
                // Dark with a light line, like the grip: it is seen on every background.
                Capsule().fill(.white.opacity(0.9))
                    .frame(width: 34, height: 4)
                    .frame(width: 84, height: 15)
                    .background(Capsule().fill(.black.opacity(0.72)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.3)))
                    .opacity(hasControls ? 1 : 0)
            }
            .contentShape(Rectangle())
            .frame(width: zone.width, height: zone.height)
            .onHover(perform: hover)
            .pointerStyle(.grabIdle)
            .gesture(DragGesture(minimumDistance: 2).onChanged { _ in window.drag() }.onEnded { _ in window.dragEnded() })
            .help("Drag to move the phone")
            .accessibilityHidden(true)
            .offset(x: zone.midX, y: zone.midY)
    }

    private func controls(_ phone: String) -> some View {
        let since: Date? = if case .live(let since) = mirror.state { since } else { nil }
        return MirrorRail(
            since: since, onStop: mirror.stop, control: control(), phone: phone, onPutBack: onPutBack, onClose: onClose,
            onKey: { mirror.keys(control())?($0) }
        )
    }

    private var grip: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(Circle().fill(.black.opacity(0.72)))
            .overlay(Circle().strokeBorder(.white.opacity(0.3)))
            .contentShape(Circle())
            .offset(x: 5, y: 5)
            .pointerStyle(.frameResize(position: .bottomTrailing))
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        let corner = resizeCorner ?? window.topLeft
                        resizeCorner = corner
                        window.resize(topLeft: corner)
                    }
                    .onEnded { _ in
                        resizeCorner = nil
                        window.resizeEnded()
                    }
            )
            .transition(.opacity)
            .help("Drag to change the size")
            .accessibilityHidden(true)
    }

    /// They stay for a moment, because there is a gap between the phone and the controls.
    private func hover(_ isInside: Bool) {
        hiding?.cancel()
        if isInside {
            if !showsControls { window.chooseSide() }
            showsControls = true
        } else {
            hiding = Task {
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled, resizeCorner == nil { showsControls = false }
            }
        }
    }
}
