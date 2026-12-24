import AppKit
import SwiftUI

@main struct MyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Orbynx", id: MainWindow.id) {
            RootView(services: delegate.services)
        }
        .defaultSize(width: 1180, height: 800)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra(isInserted: .constant(!AppDelegate.isTesting)) {
            MenuBarView(services: delegate.services)
        } label: {
            MenuBarIcon(services: delegate.services)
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
}

/// Starts the services with the app, and keeps the app going without a window.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let services = AppServices()

    /// Tests run inside the app. They must not reach the user's phones, or ask
    /// for permissions.
    static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isTesting else { return }
        services.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// A click on the icon in the Dock.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard !hasVisibleWindows else { return true }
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
