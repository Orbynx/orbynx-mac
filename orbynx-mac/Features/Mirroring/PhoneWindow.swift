import AppKit
import Observation
import SwiftUI

/// A phone in a window of its own, which has the phone's shape and stays in
/// front of other apps, on every desktop. It takes the keyboard only after a
/// click on a screen that this Mac controls, to type there.
@Observable
final class PhoneWindow {
    let mirror: ScreenMirror
    /// Of the phone's long side.
    private(set) var length: CGFloat
    /// Next to the edge of the screen, there is only room on the left.
    private(set) var hasControlsOnLeft = false
    @ObservationIgnored let panel: NSPanel
    /// Where the pointer is on the screen.
    @ObservationIgnored var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    /// From the pointer to the window's corner, while the user drags the phone.
    @ObservationIgnored private var grab: CGVector?
    @ObservationIgnored private let defaults: UserDefaults
    static let lengthKey = "orbynx.phone-window-length"

    /// - Parameter phone: where the drawn phone is on the screen now. The window
    ///   opens there, so that the phone comes out of the page.
    init(mirror: ScreenMirror, over phone: CGRect?, defaults: UserDefaults = .standard) {
        (self.mirror, self.defaults) = (mirror, defaults)
        let screen = phone.flatMap { phone in NSScreen.screens.first { $0.frame.contains(CGPoint(x: phone.midX, y: phone.midY)) } } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let saved = defaults.double(forKey: Self.lengthKey)
        let wanted = saved > 0 ? saved : phone.map { max($0.width, $0.height) } ?? PhoneWindowLayout.defaultLength
        length = PhoneWindowLayout.length(wanted, in: visible)
        panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let center = phone.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: visible.maxX - length / 2, y: visible.midY)
        place(center, in: visible)
    }

    func show(_ content: some View) {
        let view = HostingView(rootView: content)
        // Its content never decides the size of the window.
        view.sizingOptions = []
        view.frame = CGRect(origin: .zero, size: panel.frame.size)
        panel.contentView = view
        panel.orderFrontRegardless()
    }

    var metrics: PhoneMetrics { PhoneWindowLayout.metrics(mirror.shape, length: length) }
    private var center: CGPoint { CGPoint(x: panel.frame.midX, y: panel.frame.midY) }
    private var visible: CGRect { (panel.screen ?? NSScreen.main)?.visibleFrame ?? panel.frame }

    func place(_ center: CGPoint, in visible: CGRect) {
        let center = PhoneWindowLayout.center(center, body: metrics.bodySize, in: visible)
        panel.setFrame(PhoneWindowLayout.window(center: center, length: length), display: true)
    }

    /// Back into the screen, after the phone was turned or a display is gone.
    func keepVisible() { place(center, in: visible) }

    /// The user drags the phone. It may go partly out of the screen, and onto another display.
    func drag() {
        let pointer = pointer(), origin = panel.frame.origin
        let grab = grab ?? CGVector(dx: origin.x - pointer.x, dy: origin.y - pointer.y)
        self.grab = grab
        panel.setFrameOrigin(CGPoint(x: pointer.x + grab.dx, y: pointer.y + grab.dy))
    }

    func dragEnded() {
        grab = nil
        // The menu bar would cover the handle, and the phone could not be moved any more.
        let pointer = pointer()
        if let visible = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })?.visibleFrame {
            let y = PhoneWindowLayout.reachable(y: center.y, body: metrics.bodySize, in: visible)
            panel.setFrameOrigin(CGPoint(x: panel.frame.minX, y: panel.frame.minY + y - center.y))
        }
        chooseSide()
    }

    /// The controls are about to be shown.
    func chooseSide() {
        hasControlsOnLeft = center.x + metrics.bodySize.width / 2 + PhoneWindowLayout.margin > visible.maxX
    }

    /// The upper left corner of the phone, which stays while its size changes.
    var topLeft: CGPoint { CGPoint(x: center.x - metrics.bodySize.width / 2, y: center.y + metrics.bodySize.height / 2) }

    /// The user drags the lower right corner to `pointer`.
    func resize(topLeft: CGPoint) {
        let pointer = pointer()
        length = PhoneWindowLayout.length(
            PhoneWindowLayout.length(pointer: pointer, topLeft: topLeft, body: metrics.bodySize, length: length), in: visible
        )
        let body = metrics.bodySize
        let center = CGPoint(x: topLeft.x + body.width / 2, y: topLeft.y - body.height / 2)
        panel.setFrame(PhoneWindowLayout.window(center: center, length: length), display: true)
    }

    func resizeEnded() {
        defaults.set(length, forKey: Self.lengthKey)
        chooseSide()
    }

    private final class Panel: NSPanel {
        /// A window without a title bar can't by itself. `becomesKeyOnlyIfNeeded` says when.
        override var canBecomeKey: Bool { true }

        /// The empty part of the window may be outside the screen, so that the phone reaches its edge.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    /// One click is enough, also while another app is in front.
    private final class HostingView<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// The phones that are in windows of their own. They stay when the main window is closed.
@Observable
final class PhoneWindows {
    private var windows: [String: PhoneWindow] = [:]
    @ObservationIgnored private let mirrors: ScreenMirrors
    @ObservationIgnored private let device: (_ id: String) -> LinkedDevice?
    @ObservationIgnored private let canMirror: (_ id: String) -> Bool
    @ObservationIgnored private let control: (_ id: String) -> ControlAccess
    @ObservationIgnored private let onPutBack: (_ id: String) -> Void
    @ObservationIgnored private let defaults: UserDefaults

    /// - Parameter onPutBack: shows the page of that phone.
    init(
        mirrors: ScreenMirrors, device: @escaping (_ id: String) -> LinkedDevice?, canMirror: @escaping (_ id: String) -> Bool,
        control: @escaping (_ id: String) -> ControlAccess = { _ in .unsupported }, defaults: UserDefaults = .standard, onPutBack: @escaping (_ id: String) -> Void
    ) {
        (self.mirrors, self.device, self.canMirror, self.control) = (mirrors, device, canMirror, control)
        (self.defaults, self.onPutBack) = (defaults, onPutBack)
    }

    var openIds: Set<String> { Set(windows.keys) }
    func window(of id: String) -> PhoneWindow? { windows[id] }

    /// Mirroring goes on if it is on.
    func popOut(_ id: String, over phone: CGRect? = nil) {
        guard windows[id] == nil else { return }
        let window = PhoneWindow(mirror: mirrors.mirror(of: id), over: phone, defaults: defaults)
        windows[id] = window
        window.show(FloatingPhone(
            window: window, device: { [device] in device(id) }, canMirror: { [canMirror] in canMirror(id) },
            control: { [control] in control(id) },
            onPutBack: { [weak self] in self?.putBack(id) }, onClose: { [weak self] in self?.close(id) }
        ))
    }

    /// Mirroring goes on in the main window.
    func putBack(_ id: String) {
        remove(id)
        onPutBack(id)
    }

    /// Ends mirroring too: the user must see it as long as it goes on.
    func close(_ id: String) {
        guard windows[id] != nil else { return }
        mirrors.mirror(of: id).stop()
        remove(id)
    }

    /// Closes those of devices that were removed.
    func keep(only ids: [String]) { openIds.subtracting(ids).forEach(close) }

    private func remove(_ id: String) {
        guard let window = windows.removeValue(forKey: id) else { return }
        window.panel.orderOut(nil)
        // Its view would keep the display's layer.
        window.panel.contentView = nil
        window.panel.close()
    }
}
