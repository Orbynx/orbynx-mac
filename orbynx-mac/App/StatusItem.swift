import AppKit
import SwiftUI

/// The icon in the menu bar. A click opens the send box, and so do files that
/// are dragged to it. A right click opens the menu. It shows that Orbynx goes
/// on without a window.
///
/// Not a `MenuBarExtra`, which can neither take files nor tell the clicks apart.
final class StatusItem: NSObject, NSWindowDelegate, NSDraggingDestination {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let services: AppServices
    private let menu: NSMenu

    init(services: AppServices) {
        self.services = services
        menu = NSHostingMenu(rootView: MenuBarView(services: services))
        super.init()
        guard let button = item.button else { return }
        button.image = MenuBarIcon.image
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        button.toolTip = "Send files to your phone"
        button.setAccessibilityLabel("Orbynx")
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        // The window hands what is dragged over the icon to its delegate.
        button.window?.registerForDraggedTypes(FileDrop.types)
        button.window?.delegate = self
    }

    /// Where the icon is on the screen. `nil` if it isn't there: the user can hide
    /// it in the system settings, and macOS places it only a moment after the
    /// launch. Until then, its frame is at the bottom of the screen.
    var frame: CGRect? {
        guard item.isVisible, let button = item.button, let window = button.window,
              let screen = window.screen, window.frame.minY > screen.frame.midY else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// Shows how much of the files has been sent, or has arrived, until it is cancelled.
    func run() async {
        for await percent in Observations({ [box = services.box, received = services.received] in (box.progress ?? received.progress).map { Int($0 * 100) } }) {
            item.button?.title = percent.map { " \($0)%" } ?? ""
        }
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else {
            return services.boxPanel.toggle(under: frame)
        }
        // Only for this click: with a menu, the icon has no action.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    // MARK: - Dragging

    func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard FileDrop.hasFiles(sender.draggingPasteboard) else { return [] }
        services.boxPanel.open(under: frame)
        return .copy
    }

    func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        FileDrop.hasFiles(sender.draggingPasteboard) ? .copy : []
    }

    func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { true }

    func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { FileDrop.add(from: sender.draggingPasteboard, to: services.box) }
}
