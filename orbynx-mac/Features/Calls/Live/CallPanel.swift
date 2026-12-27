import AppKit
import Observation
import OrbynxProtocol
import SwiftUI

/// Shows calls in the corner of the screen, in front of other apps, while the
/// user isn't looking at the Calls page. It needs no window, and takes the
/// keyboard only after a click in its text field.
@Observable
final class CallPanel {
    /// Whose call is shown.
    private(set) var deviceId: String?
    /// Those that the user closed the panel for, by device. A new call shows it again.
    private var hidden: [String: Set<PhoneLine.Call.ID>] = [:]

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private let source: Source

    struct Source {
        var devices: () -> [LinkedDevice]
        var line: (_ deviceId: String) -> PhoneLine
        /// The device whose Calls page the user is looking at.
        var watchedDeviceId: () -> String?
        /// Whether the phone lets this Mac send texts.
        var canText: (_ deviceId: String) -> Bool
        /// Shows the Calls page of a device.
        var onOpen: (_ deviceId: String) -> Void
    }

    static let width: CGFloat = 348
    /// The window is higher than what is drawn. The rest of it is empty, and
    /// clicks there go to the app behind it.
    private static let size = CGSize(width: width + 40, height: 700)

    init(source: Source) { self.source = source }

    /// Follows the calls of all devices until it is cancelled.
    func run() async {
        for await id in Observations({ self.wanted }) { show(id) }
        show(nil)
    }

    /// The device to show: one that rings goes first.
    var wanted: String? {
        let watched = source.watchedDeviceId()
        let lines = source.devices().map(\.id).filter { $0 != watched }.map { ($0, source.line($0)) }
        func shows(_ id: String, _ call: PhoneLine.Call) -> Bool { hidden[id]?.contains(call.id) != true }
        if let ringing = lines.first(where: { id, line in line.calls.contains { $0.isRinging && shows(id, $0) } }) { return ringing.0 }
        return lines.first { id, line in line.calls.contains { shows(id, $0) } || line.notice != nil }?.0
    }

    /// Only until the next call.
    func hide() {
        guard let deviceId else { return }
        let line = source.line(deviceId)
        hidden[deviceId] = Set(line.calls.map(\.id))
        line.hideNotice()
    }

    func open() {
        if let deviceId { source.onOpen(deviceId) }
    }

    private func show(_ id: String?) {
        // Anything about the calls can change, and this comes each time.
        guard id != deviceId else { return }
        closing?.cancel()
        guard let id else {
            deviceId = nil
            // It fades out first.
            closing = Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                panel?.orderOut(nil)
            }
            return
        }
        let panel = panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible {
            // Where the user is now.
            let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
            if let visible = screen?.visibleFrame { panel.setFrame(Self.frame(in: visible), display: false) }
            panel.orderFrontRegardless()
        }
        deviceId = id
    }

    /// The upper right corner.
    static func frame(in visible: CGRect) -> CGRect {
        CGRect(x: visible.maxX - size.width, y: visible.maxY - size.height, width: size.width, height: size.height)
    }

    private func makePanel() -> NSPanel {
        let panel = Panel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let view = HostingView(rootView: CallPanelView(
            panel: self, device: { [source] id in source.devices().first { $0.id == id } }, line: source.line, canText: source.canText
        ))
        // Its content never decides the size of the window.
        view.sizingOptions = []
        view.frame = CGRect(origin: .zero, size: Self.size)
        panel.contentView = view
        return panel
    }

    private final class Panel: NSPanel {
        /// To type an answer. `becomesKeyOnlyIfNeeded` says when.
        override var canBecomeKey: Bool { true }
    }

    /// One click is enough, also while another app is in front.
    private final class HostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
