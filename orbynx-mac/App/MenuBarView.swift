import AppKit
import OrbynxProtocol
import SwiftUI

/// The menu behind the icon in the menu bar. It shows that Orbynx goes on
/// without a window, and leads back to it.
struct MenuBarView: View {
    let services: AppServices

    var body: some View {
        let devices = services.devices
        if devices.isEmpty { Text("No devices linked") }
        ForEach(devices) { device in
            Button {
                services.navigation.openNotifications(of: device.id)
                services.showWindow()
            } label: {
                Image(systemName: device.kind.symbol)
                Text(verbatim: device.name)
                Text(Self.summary(of: device, notifications: services.connections?.inbox(of: device.id).notifications.count ?? 0))
            }
        }
        Divider()
        Button("Open Orbynx") { services.showWindow() }
        Button("Settings…") {
            services.navigation.openSettings()
            services.showWindow()
        }
        Button("Quit Orbynx") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    /// Such as `Connected, 82%, 12 notifications`.
    static func summary(of device: LinkedDevice, notifications count: Int) -> String {
        var parts = [device.status.title]
        if device.status == .connected, let battery = device.battery { parts.append("\(battery.level)%") }
        if count > 0 { parts.append(count == 1 ? "1 notification" : "\(count) notifications") }
        return parts.joined(separator: ", ")
    }
}

/// The icon in the menu bar. It is always there, so it also knows how to open the window.
struct MenuBarIcon: View {
    let services: AppServices
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: Self.image)
            .accessibilityLabel("Orbynx")
            .onAppear { services.showWindow = { MainWindow.open(openWindow) } }
    }

    /// The core with one orbit, which passes in front of it. macOS colors it.
    private static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: rect.midX, y: rect.midY)
            context.fillEllipse(in: CGRect(x: -4.6, y: -4.6, width: 9.2, height: 9.2))
            context.rotate(by: 24 * .pi / 180)
            let orbit = CGRect(x: -8.2, y: -2.3, width: 16.4, height: 4.6)
            // A gap between the core and the orbit in front of it.
            context.saveGState()
            context.clip(to: CGRect(x: -9, y: -9, width: 18, height: 9))
            context.setBlendMode(.clear)
            context.setLineWidth(3.2)
            context.strokeEllipse(in: orbit)
            context.restoreGState()
            // Behind the core, it is hidden.
            context.setBlendMode(.destinationOver)
            context.setLineWidth(1.2)
            context.strokeEllipse(in: orbit)
            return true
        }
        image.isTemplate = true
        return image
    }()
}
