import CoreGraphics
import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// When the panel is shown, and for which phone.
@Suite("CallPanel")
struct CallPanelTests {
    private final class Phones {
        let lines = ["a": PhoneLine(), "b": PhoneLine()]
        var watched: String?
        var devices: [LinkedDevice] {
            ["a", "b"].map { LinkedDevice(id: $0, name: $0, model: "", platform: "", kind: .phone, fingerprint: "", pairedAt: .now, lastConnectedAt: nil) }
        }
        func set(_ id: String, _ calls: [(String, PhoneCall.State)]) {
            lines[id]!.update(.init(access: true, calls: calls.map { .init(id: $0.0, state: $0.1) }))
        }
    }

    private let phones = Phones()
    private func panel() -> CallPanel {
        CallPanel(source: .init(
            devices: { [phones] in phones.devices }, line: { [phones] in phones.lines[$0]! }, watchedDeviceId: { [phones] in phones.watched },
            canText: { _ in true }, onOpen: { _ in }
        ))
    }

    @Test func thePhoneThatRingsGoesFirst() {
        let panel = panel()
        #expect(panel.wanted == nil)
        phones.set("a", [("1", .active)])
        #expect(panel.wanted == "a")
        phones.set("b", [("2", .ringing)])
        #expect(panel.wanted == "b")
        phones.set("b", [])
        #expect(panel.wanted == "a")
    }

    @Test func thePageShowsItToo() {
        let panel = panel()
        phones.set("a", [("1", .ringing)])
        phones.watched = "a"
        #expect(panel.wanted == nil)
        phones.watched = "b"
        #expect(panel.wanted == "a")
    }

    @Test func aHiddenCallStaysHiddenButANewOneIsShown() async throws {
        let panel = panel()
        phones.set("a", [("1", .active)])
        let run = Task { await panel.run() }
        defer { run.cancel() }
        try await eventually("shown") { panel.deviceId == "a" }
        panel.hide()
        try await eventually("hidden") { panel.deviceId == nil }
        phones.set("a", [("1", .holding)])
        #expect(panel.wanted == nil)
        phones.set("a", [("1", .active), ("2", .ringing)])
        try await eventually("shown again") { panel.deviceId == "a" }
        phones.set("a", [])
        try await eventually("over") { panel.deviceId == nil }
    }

    /// Something that didn't work must not go unseen.
    @Test func aNoticeIsShownWithoutACall() {
        let panel = panel()
        phones.lines["b"]!.place("not a number")
        #expect(panel.wanted == "b")
        phones.lines["b"]!.hideNotice()
        #expect(panel.wanted == nil)
    }

    @Test func itIsInTheUpperRightCorner() {
        let visible = CGRect(x: 100, y: 50, width: 1440, height: 800)
        let frame = CallPanel.frame(in: visible)
        #expect(frame.maxX == visible.maxX && frame.maxY == visible.maxY && frame.width > CallPanel.width)
    }
}
