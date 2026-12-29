import AppKit
import SwiftUI

@main struct MyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        // Also without a window, so no view can do this.
        let _ = delegate.services.showWindow = { MainWindow.open(openWindow) }
        Window("Orbynx", id: MainWindow.id) {
            RootView(services: delegate.services)
        }
        .defaultSize(width: 1180, height: 800)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
        // Shared files open the send box, not this window.
        .handlesExternalEvents(matching: [])
        .commands {
            CommandGroup(after: .newItem) {
                Button("Send Files…") { delegate.services.openBox() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    delegate.services.navigation.openSettings()
                    delegate.services.showWindow()
                }
                .keyboardShortcut(",", modifiers: .command)
                Button("Themes…") {
                    delegate.services.navigation.showsThemes = true
                    delegate.services.showWindow()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
    }
}

/// The app's only window.
enum MainWindow {
    static let id = "main"

    static func open(_ openWindow: OpenWindowAction) {
        openWindow(id: id)
        NSApp.activate()
    }

    /// A phone's own window doesn't count.
    static var isVisible: Bool { current?.isVisible == true }

    /// Turns a frame in the window's content, where y grows downwards, into one on the screen.
    static func onScreen(_ frame: CGRect) -> CGRect? {
        guard let content = current?.contentView, let window = content.window, !frame.isEmpty else { return nil }
        let y = content.isFlipped ? frame.minY : content.bounds.height - frame.maxY
        return window.convertToScreen(content.convert(CGRect(x: frame.minX, y: y, width: frame.width, height: frame.height), to: nil))
    }

    private static var current: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(id) == true } }
}

/// Starts the services with the app, and keeps the app going without a window.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let services = AppServices()
    private var statusItem: StatusItem?

    /// Tests run inside the app. They must not reach the user's phones, or ask
    /// for permissions.
    static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isTesting else { return }
        TemporaryCopy.removeAll()
        services.start()
        let statusItem = StatusItem(services: services)
        self.statusItem = statusItem
        services.iconFrame = { statusItem.frame }
        Task { await statusItem.run() }
    }

    /// Files that the user shared with Orbynx in another app. The extension in
    /// `ShareExtension` hands them over.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !Self.isTesting else { return }
        services.collect(urls.filter(\.isFileURL))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// A click on the icon in the Dock.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !(hasVisibleWindows && MainWindow.isVisible) else { return true }
        services.showWindow()
        return false
    }

    /// Waits until the banners are gone, but not long: quitting must always work.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        var isOver = false
        func quit() {
            guard !isOver else { return }
            isOver = true
            sender.reply(toApplicationShouldTerminate: true)
        }
        Task {
            await services.stop()
            quit()
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            quit()
        }
        return .terminateLater
    }
}
