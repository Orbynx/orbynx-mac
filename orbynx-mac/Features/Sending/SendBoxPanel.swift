import AppKit
import Observation
import SwiftUI

/// The send box in a small window under the icon in the menu bar. It stays in
/// front of other apps, so that the user can drag files to it, and never takes
/// the keyboard away from them.
@Observable
final class SendBoxPanel {
    private(set) var isOpen = false
    /// The user holds files over it.
    private(set) var isTargeted = false
    /// The picker for files is open.
    private(set) var isPicking = false

    @ObservationIgnored let box: SendBox
    /// The box also shows what comes from the phones.
    @ObservationIgnored let received: ReceivedFiles
    @ObservationIgnored private let onOpenApp: () -> Void
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var closing: Task<Void, Never>?
    /// Where the box is drawn in the window, from the top left.
    @ObservationIgnored private var card = CGRect.zero

    static let width: CGFloat = 304
    static let margin: CGFloat = 20
    /// The window is higher than what is drawn, because the box grows. The rest
    /// is empty, and clicks there go to the app behind it.
    static let size = CGSize(width: width + 2 * margin, height: 840)

    init(box: SendBox, received: ReceivedFiles, onOpenApp: @escaping () -> Void) {
        (self.box, self.received, self.onOpenApp) = (box, received, onOpenApp)
    }

    /// - Parameter icon: the frame of the icon on the screen. Without it, the
    ///   box opens in the upper right corner.
    func open(under icon: CGRect? = nil) {
        closing?.cancel()
        let panel = panel ?? makePanel()
        self.panel = panel
        // One that is open stays where the user moved it.
        if !panel.isVisible {
            let point = icon.map { CGPoint(x: $0.midX, y: $0.midY) } ?? NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
            if let visible = screen?.visibleFrame { panel.setFrame(Self.frame(under: icon, in: visible), display: false) }
        }
        panel.orderFrontRegardless()
        isOpen = true
    }

    /// What is being sent goes on.
    func close() {
        guard isOpen else { return }
        (isOpen, isTargeted) = (false, false)
        box.removeFinished()
        received.removeFinished()
        // It fades out first.
        closing = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            panel?.orderOut(nil)
        }
    }

    func toggle(under icon: CGRect?) { isOpen ? close() : open(under: icon) }

    func openApp() { onOpenApp() }

    /// Centered under the icon, but always on the screen.
    static func frame(under icon: CGRect?, in visible: CGRect) -> CGRect {
        let center = icon?.midX ?? visible.maxX
        let x = min(max(center - size.width / 2, visible.minX), visible.maxX - size.width)
        return CGRect(x: x, y: visible.maxY - size.height, width: size.width, height: size.height)
    }

    /// Lets the user pick files, for those who don't drag.
    func pickFiles() {
        guard !isPicking else { return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.allowsMultipleSelection = true
        picker.prompt = "Add"
        picker.message = "Choose files or folders to send"
        isPicking = true
        NSApp.activate()
        picker.begin { [weak self] response in
            guard let self else { return }
            isPicking = false
            if response == .OK { Task { await self.box.add(picker.urls) } }
        }
    }

    func cardMoved(to frame: CGRect) { card = frame }

    private func makePanel() -> NSPanel {
        let panel = Panel(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Below the picker for files, which has the level of a dialog.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.onEscape = { [weak self] in self?.close() }
        let view = HostingView(rootView: SendBoxPanelView(panel: self))
        // Its content never decides the size of the window.
        view.sizingOptions = []
        view.frame = CGRect(origin: .zero, size: Self.size)
        view.accepts = { [weak self] in self?.card.contains($0) ?? false }
        view.onTarget = { [weak self] in self?.isTargeted = $0 }
        view.onDrop = { [weak self] pasteboard in self.map { FileDrop.add(from: pasteboard, to: $0.box) } ?? false }
        view.registerForDraggedTypes(FileDrop.types)
        panel.contentView = view
        return panel
    }

    private final class Panel: NSPanel {
        var onEscape: () -> Void = {}
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { onEscape() }
    }

    /// Takes files itself, because SwiftUI's drops don't know promised ones.
    private final class HostingView: NSHostingView<SendBoxPanelView> {
        /// Whether the box is drawn at a point, from the top left.
        var accepts: (CGPoint) -> Bool = { _ in false }
        var onTarget: (Bool) -> Void = { _ in }
        var onDrop: (NSPasteboard) -> Bool = { _ in false }

        /// One click is enough, also while another app is in front.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

        override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
            var point = convert(sender.draggingLocation, from: nil)
            if !isFlipped { point.y = bounds.height - point.y }
            let isInside = accepts(point) && FileDrop.hasFiles(sender.draggingPasteboard)
            onTarget(isInside)
            return isInside ? .copy : []
        }

        override func draggingExited(_ sender: (any NSDraggingInfo)?) { onTarget(false) }
        override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { true }

        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            onTarget(false)
            return onDrop(sender.draggingPasteboard)
        }
    }
}
