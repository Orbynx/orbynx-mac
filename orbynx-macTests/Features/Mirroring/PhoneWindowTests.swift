import AppKit
import OrbynxProtocol
import SwiftUI
import Testing
@testable import orbynx_mac

/// A phone in its own window.
@Suite("Phone window", .timeLimit(.minutes(1)))
struct PhoneWindowTests {
    private typealias Layout = PhoneWindowLayout
    private static let screen = CGRect(x: 0, y: 60, width: 1440, height: 800)
    private static let turned = ScreenShape(size: .init(width: 2340, height: 1080), cornerRadius: 118, cutouts: [])

    // MARK: - Layout

    @Test func thePhoneCanTurnInItsWindow() {
        let window = Layout.window(center: CGPoint(x: 500, y: 400), length: 560)
        #expect(window.midX == 500 && window.midY == 400 && window.width == window.height)
        for shape in [ScreenShape.typical, Self.turned] {
            let body = Layout.metrics(shape, length: 560).bodySize
            #expect(max(body.width, body.height) <= 560)
            #expect(window.width - body.width >= 2 * Layout.margin, "room for the controls")
        }
    }

    @Test func theSizeHasLimits() {
        #expect(Layout.length(10, in: Self.screen) == 300)
        #expect(Layout.length(500, in: Self.screen) == 500)
        #expect(Layout.length(5000, in: Self.screen) == 778, "not taller than the screen, with its handle")
        #expect(Layout.length(500, in: CGRect(x: 0, y: 0, width: 200, height: 100)) == 300, "a tiny screen")
    }

    @Test func theWholePhoneStaysVisible() {
        let body = CGSize(width: 200, height: 400)
        func center(_ x: CGFloat, _ y: CGFloat) -> CGPoint { Layout.center(CGPoint(x: x, y: y), body: body, in: Self.screen) }
        #expect(center(700, 400) == CGPoint(x: 700, y: 400))
        #expect(center(-900, -900) == CGPoint(x: 100, y: 260))
        #expect(center(9000, 9000) == CGPoint(x: 1340, y: 638))
        #expect(Layout.center(.zero, body: CGSize(width: 9000, height: 9000), in: Self.screen) == CGPoint(x: 720, y: 449), "too large")
    }

    @Test func theHandleIsAtTheTopAndCanAlwaysBeReached() {
        for shape in [ScreenShape.typical, Self.turned] {
            let metrics = Layout.metrics(shape, length: 560), zone = Layout.handleZone(shape, metrics)
            let screenTop = -metrics.screen.height / 2
            #expect(zone.maxY <= screenTop + 0.001 && zone.minY == -metrics.bodySize.height / 2 - Layout.handle, "never on the screen")
            for button in SideButtons.Button.allCases {
                #expect(!zone.intersects(PhoneButtonPlace(button, shape: shape, metrics: metrics).zone.insetBy(dx: 0.01, dy: 0.01)))
            }
        }
        let body = CGSize(width: 200, height: 400)
        #expect(Layout.reachable(y: 400, body: body, in: Self.screen) == 400)
        #expect(Layout.reachable(y: 900, body: body, in: Self.screen) == 638, "under the menu bar")
        #expect(Layout.reachable(y: -900, body: body, in: Self.screen) == -140, "behind the Dock")
    }

    @Test func theCornerFollowsThePointer() {
        let topLeft = CGPoint(x: 100, y: 700), body = CGSize(width: 200, height: 400)
        func length(_ x: CGFloat, _ y: CGFloat) -> CGFloat { Layout.length(pointer: CGPoint(x: x, y: y), topLeft: topLeft, body: body, length: 400) }
        #expect(abs(length(300, 300) - 400) < 0.001, "where it is")
        #expect(abs(length(500, -100) - 800) < 0.001, "twice as far")
        #expect(length(0, 900) == 0, "on the other side")
    }

    // MARK: - The windows

    private func windows(put: @escaping (String) -> Void = { _ in }) throws -> (ScreenMirrors, PhoneWindows) {
        let mirrors = ScreenMirrors { _, _ in
            try? await Task.sleep(for: .seconds(60))
            return .cancelled
        }
        let device = LinkedDevice(id: "a", name: "Pixel", model: "", platform: "", kind: .phone, fingerprint: "", pairedAt: .now, lastConnectedAt: nil, status: .connected)
        let defaults = try #require(UserDefaults(suiteName: "phone-window-tests"))
        defaults.removePersistentDomain(forName: "phone-window-tests")
        return (mirrors, PhoneWindows(mirrors: mirrors, device: { _ in device }, canMirror: { _ in true }, defaults: defaults, onPutBack: put))
    }

    @Test func mirroringGoesOnOutsideAndBack() throws {
        var back: [String] = []
        let (mirrors, windows) = try windows(put: { back.append($0) })
        mirrors.mirror(of: "a").start()
        mirrors.mirror(of: "b").start()
        windows.popOut("a")
        let window = try #require(windows.window(of: "a"))
        windows.popOut("a")
        #expect(windows.window(of: "a") === window && windows.openIds == ["a"], "only one")
        #expect(window.panel.isVisible && window.panel.level == .floating && !window.panel.isOpaque)

        mirrors.stopAll(except: windows.openIds) // The main window was closed.
        #expect(mirrors.mirror(of: "a").isRunning && !mirrors.mirror(of: "b").isRunning)

        windows.putBack("a")
        #expect(back == ["a"] && windows.openIds.isEmpty && !window.panel.isVisible)
        #expect(mirrors.mirror(of: "a").isRunning)
    }

    @Test func closingOrRemovingEndsMirroring() throws {
        let (mirrors, windows) = try windows()
        let mirror = mirrors.mirror(of: "a")
        for end in [{ windows.close("a") }, { windows.keep(only: ["b"]) }] {
            mirror.start()
            windows.popOut("a")
            end()
            #expect(windows.openIds.isEmpty && mirror.state == .idle)
        }
        windows.close("a")
    }

    /// With real events, also while another app is in front.
    @Test func theTopOfThePhoneMovesIt() async throws {
        let (mirrors, windows) = try windows()
        windows.popOut("a")
        let window = try #require(windows.window(of: "a")), panel = window.panel
        var pointer = CGPoint(x: 600, y: 400)
        window.pointer = { pointer }
        try await Task.sleep(for: .milliseconds(300))
        let start = panel.frame
        // On the upper edge of the phone.
        let middle = CGPoint(x: start.width / 2, y: start.height / 2 + window.metrics.bodySize.height / 2 - 4)
        func send(_ type: NSEvent.EventType, _ offset: CGFloat) throws {
            panel.sendEvent(try #require(NSEvent.mouseEvent(
                with: type, location: CGPoint(x: middle.x + offset, y: middle.y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1
            )))
        }
        try send(.leftMouseDown, 0)
        try send(.leftMouseDragged, 5)
        pointer = CGPoint(x: 480, y: 450)
        try send(.leftMouseDragged, 10)
        try send(.leftMouseUp, 10)
        let visible = try #require(NSScreen.screens.first { $0.frame.contains(pointer) }?.visibleFrame)
        let y = Layout.reachable(y: start.midY + 50, body: window.metrics.bodySize, in: visible)
        #expect(panel.frame.minX == start.minX - 120 && abs(panel.frame.midY - y) < 1)
        #expect(mirrors.mirror(of: "a").state == .idle, "nothing was clicked")

        // The next drag starts from the new place.
        let next = panel.frame
        pointer = CGPoint(x: 10, y: 10)
        window.drag()
        #expect(panel.frame == next)
        window.dragEnded()
        windows.close("a")
    }

    @Test func theSizeIsKept() throws {
        let (_, windows) = try windows()
        windows.popOut("a")
        let window = try #require(windows.window(of: "a"))
        let corner = window.topLeft
        window.pointer = { CGPoint(x: corner.x + 150, y: corner.y - 330) }
        window.resize(topLeft: corner)
        window.resizeEnded()
        #expect(abs(window.topLeft.x - corner.x) < 1 && abs(window.topLeft.y - corner.y) < 1, "the other corner stays")
        let length = window.length
        #expect((300..<400).contains(length))
        windows.close("a")
        windows.popOut("a")
        #expect(windows.window(of: "a")?.length == length)
        windows.close("a")
    }

    /// The page and the window have one layer between them.
    @Test func theVideoMovesAlong() {
        let display = ScreenDisplay()
        let (page, window) = (ScreenView.LayerView(display: display), ScreenView.LayerView(display: display))
        window.frame = CGRect(x: 0, y: 0, width: 100, height: 200)
        window.layout()
        page.frame = CGRect(x: 0, y: 0, width: 10, height: 20)
        page.layout()
        #expect(display.layer.superlayer === window.layer && display.layer.frame.size == window.frame.size)
    }
}
