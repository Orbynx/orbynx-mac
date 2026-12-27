import SwiftUI

/// The content of a phone's own window. The whole phone moves the window. The
/// controls appear next to it while the pointer is there.
struct FloatingPhone: View {
    let window: PhoneWindow
    let device: () -> LinkedDevice?
    let canMirror: () -> Bool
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
            PhoneFrame(shape: mirror.shape, metrics: metrics, isFloating: true) {
                PhoneScreen(device: device, mirror: mirror, canMirror: canMirror(), metrics: metrics)
            }
            .contentShape(Rectangle())
            // The window moves along, so the gesture's own coordinates can't be used.
            .gesture(DragGesture(minimumDistance: 2).onChanged { _ in window.drag() }.onEnded { _ in window.dragEnded() })
            .allowsWindowActivationEvents(true)
            .overlay(alignment: .bottomTrailing) { if hasControls { grip } }
            .onHover(perform: hover)
            .overlay(alignment: window.hasControlsOnLeft ? .leading : .trailing) {
                if hasControls {
                    controls
                        .onHover(perform: hover)
                        .offset(x: (MirrorRail.width + 10) * (window.hasControlsOnLeft ? -1 : 1))
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion || resizeCorner != nil ? nil : .spring(response: 0.5, dampingFraction: 0.82), value: mirror.shape)
            .animation(.easeOut(duration: 0.18), value: hasControls)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: mirror.shape) { window.keepVisible() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in window.keepVisible() }
            .environment(\.colorScheme, Theme.isDark ? .dark : .light)
        }
    }

    private var controls: some View {
        let since: Date? = if case .live(let since) = mirror.state { since } else { nil }
        return MirrorRail(since: since, onStop: mirror.stop, onPutBack: onPutBack, onClose: onClose)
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
