import AppKit
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// The mouse and the keyboard on a phone's screen, with real events.
@Suite("Control", .timeLimit(.minutes(1)))
struct ControlTests {
    private let view = ScreenView.LayerView(display: ScreenDisplay())
    private let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 100, height: 200), styleMask: .borderless, backing: .buffered, defer: true)

    private final class Log { var inputs: [ControlInput] = [] }
    private let log = Log()

    init() {
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.videoSize = CGSize(width: 200, height: 400)
        view.onInput = { [log] in log.inputs.append($0) }
    }

    /// `down 10,20` and so on, in pixels of the video.
    private var touches: [String] {
        log.inputs.compactMap {
            guard case .touch(let phase, let place, _, _) = $0 else { return nil }
            return "\(phase) \(Int(place.x)),\(Int(place.y))"
        }
    }

    /// In points from the top left of the screen.
    private func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: CGPoint(x: x, y: 200 - y), modifierFlags: [], timestamp: 1, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    private func key(_ characters: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 1, windowNumber: window.windowNumber, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    // MARK: - Touch

    @Test func theMouseIsOneFinger() throws {
        view.mouseDown(with: try mouse(.leftMouseDown, 10, 20))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 30, 40))
        view.mouseUp(with: try mouse(.leftMouseUp, 31, 41))
        view.mouseUp(with: try mouse(.leftMouseUp, 31, 41))
        #expect(touches == ["down 20,40", "move 60,80", "up 62,82"])
    }

    @Test func noFingerStaysDown() throws {
        view.mouseDown(with: try mouse(.leftMouseDown, 10, 20))
        view.onInput = nil
        #expect(touches == ["down 20,40", "up 20,40"])
        #expect(view.hitTest(CGPoint(x: 5, y: 5)) == nil, "clicks go through a screen that this Mac doesn't control")
        #expect(!view.acceptsFirstResponder && !view.needsPanelToBecomeKey)
    }

    @Test func aPlaceIsInTheVideo() throws {
        let video = CGSize(width: 864, height: 1920)
        let touch = try #require(TouchScreen(id: 1, phase: .move, at: CGPoint(x: -5, y: 5000), in: video, time: 1))
        #expect(touch.x == 0 && touch.y == 1919 && touch.time == 1000)
        #expect(TouchScreen(id: 1, phase: .move, at: CGPoint(x: CGFloat.nan, y: 0), in: video, time: 1) == nil)
        #expect(TouchScreen(id: 1, phase: .move, at: .zero, in: .zero, time: 1) == nil)
        #expect(TouchScreen(id: 1, phase: .move, at: .zero, in: video, time: -1) == nil)
    }

    // MARK: - Scrolling

    @Test func scrollingIsAFingerThatDrags() {
        var finger = ScrollFinger()
        let space = CGSize(width: 100, height: 200), pointer = CGPoint(x: 50, y: 100)
        func scroll(_ dy: CGFloat) -> [ScrollFinger.Step] { finger.scroll(by: CGVector(dx: 0, dy: dy), pointer: pointer, in: space) }
        #expect(scroll(0).isEmpty)
        #expect(scroll(-10) == [.down(pointer), .move(CGPoint(x: 50, y: 90))])
        #expect(scroll(0).isEmpty)
        #expect(scroll(-80) == [.move(CGPoint(x: 50, y: 10))])
        // At the edge, it lets go and starts again.
        #expect(scroll(-30) == [.up(CGPoint(x: 50, y: 10)), .down(pointer), .move(CGPoint(x: 50, y: 70))])
        #expect(finger.end() == [.up(CGPoint(x: 50, y: 70))] && finger.end().isEmpty && finger.place == nil)
        #expect(scroll(-900) == [.down(pointer), .move(CGPoint(x: 50, y: 0))], "never outside")
    }

    @Test func aTinyScrollIsNeverATap() {
        var finger = ScrollFinger()
        let space = CGSize(width: 100, height: 200), pointer = CGPoint(x: 50, y: 100)
        func scroll(_ dy: CGFloat) -> [ScrollFinger.Step] { finger.scroll(by: CGVector(dx: 0, dy: dy), pointer: pointer, in: space) }
        #expect(scroll(-3).isEmpty && finger.end().isEmpty)
        #expect(scroll(-3).isEmpty, "the last one doesn't count")
        #expect(scroll(-2) == [.down(pointer), .move(CGPoint(x: 50, y: 95))], "nothing is lost")
        // The same after the edge.
        #expect(scroll(-94) == [.move(CGPoint(x: 50, y: 1))])
        #expect(scroll(-2) == [.up(CGPoint(x: 50, y: 1))])
        #expect(finger.end().isEmpty)
    }

    @Test func aScrollStartsAwayFromTheEdges() {
        // Android goes back from the sides, and opens the notifications from the top.
        for pointer in [CGPoint(x: 1, y: 1), CGPoint(x: 99, y: 199), CGPoint(x: -50, y: 900)] {
            var finger = ScrollFinger()
            let steps = finger.scroll(by: CGVector(dx: 0, dy: 20), pointer: pointer, in: CGSize(width: 100, height: 200))
            guard case .down(let place)? = steps.first else { Issue.record("not down"); continue }
            #expect((13.9...86.1).contains(place.x) && (27.9...172.1).contains(place.y))
        }
    }

    @Test func aWheelLetsGoByItself() async throws {
        let source = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0))
        view.scrollWheel(with: try #require(NSEvent(cgEvent: source)))
        #expect(touches.count == 2 && touches[0].hasPrefix("down"))
        try await eventually("up") { touches.last?.hasPrefix("up") == true }
        #expect(touches.count == 3)
    }

    // MARK: - Keyboard

    @Test func typing() throws {
        view.keyDown(with: try key("a", 0))
        view.keyDown(with: try key("\r", 36))
        view.keyDown(with: try key("\u{7f}", 51))
        view.keyDown(with: try key("\u{1b}", 53))
        view.keyDown(with: try key(String(UnicodeScalar(NSLeftArrowFunctionKey)!), 123, [.numericPad, .function]))
        view.keyDown(with: try key("\t", 48))
        #expect(log.inputs == [.text("a"), .key(.enter), .key(.backspace), .key(.back), .key(.left), .key(.tab)])
        view.keyDown(with: try key("c", 8, .command))
        view.keyDown(with: try key("\u{1}", 0, .control))
        #expect(log.inputs.count == 6, "shortcuts are for the Mac")
    }

    @Test func anInputMethodSendsOnlyTheResult() {
        view.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(view.hasMarkedText() && log.inputs.isEmpty)
        view.insertText("你", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(!view.hasMarkedText() && log.inputs == [.text("你")])
    }

    @Test func longTextsAreSplitBetweenCharacters() {
        let family = "👨‍👩‍👧‍👦"
        let text = String(repeating: "a", count: 995) + family + "b"
        #expect(TypeText.parts(of: text) == [String(repeating: "a", count: 995), family + "b"])
        #expect(TypeText.parts(of: "a\r\nb\rc\u{0}\u{1b}\u{85}d\t") == ["a\nb\ncd\t"])
        #expect(TypeText.parts(of: "\u{0}").isEmpty && TypeText.parts(of: "").isEmpty)
        let long = TypeText.parts(of: String(repeating: "é", count: 50_000))
        #expect(long.count == 20 && long.allSatisfy { $0.utf16.count == 1000 })
    }

    // MARK: - The buttons

    @Test func theVolumeGoesOnWhileItsButtonIsHeld() async throws {
        let buttons = SideButtons(holdDelay: .milliseconds(30), repeatDelay: .milliseconds(10))
        var keys: [PressKey.Key] = []
        buttons.press(.volumeUp) { keys.append($0) }
        buttons.press(.volumeUp) { keys.append($0) }
        #expect(keys == [.volumeUp] && buttons.pressed == .volumeUp)
        try await eventually("again") { keys.count >= 3 }
        buttons.release { keys.append($0) }
        let count = keys.count
        try await Task.sleep(for: .milliseconds(60))
        #expect(keys.count == count && buttons.pressed == nil && Set(keys) == [.volumeUp])
    }

    @Test func thePowerButtonHasAMenuWhenHeld() async throws {
        let buttons = SideButtons(holdDelay: .milliseconds(30))
        var keys: [PressKey.Key] = []
        buttons.press(.power) { keys.append($0) }
        #expect(keys.isEmpty)
        buttons.release { keys.append($0) }
        #expect(keys == [.power])
        buttons.press(.power) { keys.append($0) }
        try await eventually("menu") { keys.count == 2 }
        buttons.release { keys.append($0) }
        #expect(keys == [.power, .powerMenu], "and the screen stays on")
    }

    @Test(arguments: [CGSize(width: 1080, height: 2340), CGSize(width: 2340, height: 1080)])
    func theButtonsDoNotCoverEachOther(pixels: CGSize) {
        for camera in [CGRect(x: 40, y: 500, width: 70, height: 70), CGRect(x: 2200, y: 500, width: 70, height: 70)] {
            let shape = ScreenShape(size: pixels, cornerRadius: 118, cutouts: [camera])
            let metrics = PhoneMetrics(shape: shape, fitting: CGSize(width: 500, height: 500))
            let places = SideButtons.Button.allCases.map { PhoneButtonPlace($0, shape: shape, metrics: metrics) }
            for (index, place) in places.enumerated() {
                #expect(min(place.zone.width, place.zone.height) >= 14)
                for other in places[(index + 1)...] {
                    let common = place.zone.insetBy(dx: 0.1, dy: 0.1).intersection(other.zone.insetBy(dx: 0.1, dy: 0.1))
                    #expect(common.isNull)
                }
            }
        }
    }

    @Test func aHintSaysWhatIsMissing() {
        #expect(ControlAccess.allowed.hint(phone: "Pixel") == nil)
        #expect(ControlAccess.notAllowed.hint(phone: "Pixel")?.contains("Allow Control") == true)
        #expect(ControlAccess.unsupported.hint(phone: "Pixel")?.contains("Update") == true)
    }
}
