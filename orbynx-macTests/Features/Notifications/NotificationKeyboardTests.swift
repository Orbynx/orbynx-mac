import AppKit
import OrbynxNoise
import OrbynxProtocol
import SwiftUI
import Testing
@testable import orbynx_mac

/// The page's keys, as real key events in a window. The list gets them before
/// a text field in it, so typing needs its own test.
@Suite("NotificationKeyboard", .timeLimit(.minutes(1)))
final class NotificationKeyboardTests {
    private let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))

    private struct Page: View {
        let connections: DeviceConnections
        var body: some View {
            if let device = connections.devices.first {
                NotificationsView(device: device, inbox: connections.inbox(of: device.id)).frame(width: 800, height: 600)
            }
        }
    }

    private func press(_ code: UInt16, _ character: String, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
        )!
        if flags.contains(.command) { _ = window.performKeyEquivalent(with: event) } else { window.sendEvent(event) }
    }

    @Test func keysGoToTheFieldWhileTypingAndToTheListOtherwise() async throws {
        let phone = try await FakePhone()
        defer { phone.stop() }
        let ids = (1...3).map { String(format: "%032x", $0) }
        phone.reports = [.notificationSync(.init(access: true, ids: ids))] + ids.enumerated().map { index, id in
            .notificationPosted(.init(
                id: id, revision: String(format: "%016x", index), app: .init(id: "chat", name: "Chat"), title: "Maya", text: "Hello",
                time: Int64(100 - index), alerts: true, clearable: true, actions: [.init(id: 0, title: "Reply", kind: .reply)]
            ))
        }
        phone.answerNotifications = { message in
            guard case .pressNotification(let command) = message else { return [] }
            return [.notificationResult(.init(request: command.request))]
        }
        try phone.link(in: store)
        let identity = try OrbynxNoise.DeviceIdentity.generate(config: defaultNoiseConfig())
        let connections = DeviceConnections(store: store, thisMac: DeviceSessionTests.mac, endpoints: { _ in [phone.endpoint] }) { key, endpoint in
            try await .initiate(on: TCPConnection(to: endpoint), identity: identity, remotePublicKey: key)
        }
        let running = Task { await connections.run() }
        defer { running.cancel() }
        let inbox = connections.inbox(of: phone.id)
        try await eventually("three notifications") { inbox.notifications.count == 3 }

        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Page(connections: connections))
        window.orderFrontRegardless()
        defer { window.close() }
        func isTyping() -> Bool { window.firstResponder is NSText }

        // The first card, and its reply.
        try await eventually("a reply field") {
            if !isTyping() {
                press(126, "\u{F700}", [.numericPad, .function], in: window)
                press(15, "r", in: window)
            }
            return isTyping()
        }
        let field = try #require(window.firstResponder as? NSTextView)
        for character in "no" { press(0, String(character), in: window) }
        try await eventually("typed") { field.string == "no" }
        press(51, "\u{7F}", .command, in: window)
        try await eventually("the line is deleted") { field.string.isEmpty }
        #expect(inbox.notifications.count == 3, "no notification is cleared while typing")

        for character in "r u ok" { press(character == " " ? 49 : 0, String(character), in: window) }
        try await eventually("typed again") { field.string == "r u ok" }
        press(36, "\r", in: window)
        try await eventually("sent") {
            phone.received.contains { if case .pressNotification(let command) = $0 { command.text == "r u ok" } else { false } }
        }

        // Back in the list.
        try await eventually("the list has the focus") { !isTyping() && window.firstResponder !== window }
        press(51, "\u{7F}", in: window)
        try await eventually("one is cleared") { inbox.notifications.count == 2 }
        press(51, "\u{7F}", .command, in: window)
        try await eventually("all are cleared") { inbox.notifications.isEmpty }
        // The bar with Undo appears first.
        try await eventually("all are back") {
            press(6, "z", .command, in: window)
            return !inbox.notifications.isEmpty
        }
    }
}
