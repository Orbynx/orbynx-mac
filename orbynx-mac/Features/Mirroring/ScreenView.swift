import AVFoundation
import OrbynxProtocol
import SwiftUI

/// Shows the pictures of a `ScreenDisplay`, and turns the mouse and the keyboard
/// into what a finger does there. Without `onInput`, it only shows them, and
/// clicks go through it.
struct ScreenView: NSViewRepresentable {
    let display: ScreenDisplay
    /// Of the video, in pixels.
    var size = CGSize.zero
    var onInput: ((ControlInput) -> Void)?

    func makeNSView(context: Context) -> LayerView { LayerView(display: display) }

    func updateNSView(_ view: LayerView, context: Context) {
        view.videoSize = size
        view.onInput = onInput
    }

    static func dismantleNSView(_ view: LayerView, coordinator: ()) { view.onInput = nil }

    final class LayerView: NSView, NSTextInputClient {
        private let display: ScreenDisplay
        var videoSize = CGSize.zero
        var onInput: ((ControlInput) -> Void)? {
            willSet { if newValue == nil { liftFingers() } }
        }

        /// Where the mouse button went down and is now, while it is down.
        private var finger: CGPoint?
        private var scrolling = ScrollFinger()
        /// Ends the scrolling with a wheel, which doesn't say when it is over.
        private var wheelEnd: Task<Void, Never>?
        /// What an input method composes. The phone gets only the result.
        private var composing = ""

        init(display: ScreenDisplay) {
            self.display = display
            super.init(frame: .zero)
            wantsLayer = true
            // Takes the layer from the view of the last time that the page was open.
            layer?.addSublayer(display.layer)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

        override var isFlipped: Bool { true }

        override func layout() {
            super.layout()
            // The page and the phone's own window take it from each other.
            guard display.layer.superlayer === layer else { return }
            // The layer must keep up with the frame around it, not follow later.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            display.layer.frame = bounds
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { display.redraw() } else { liftFingers() }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { onInput == nil ? nil : super.hitTest(point) }

        // MARK: - Touch

        /// One click is enough, also while another app is in front.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        /// Dragging here is for the phone.
        override var mouseDownCanMoveWindow: Bool { false }
        /// The phone's own window gets the keyboard only after a click on the screen.
        override var needsPanelToBecomeKey: Bool { onInput != nil }
        override var acceptsFirstResponder: Bool { onInput != nil }
        override var focusRingType: NSFocusRingType { get { .none } set {} }

        private func place(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

        private func touch(_ phase: TouchScreen.Phase, _ point: CGPoint, _ event: TimeInterval) {
            guard bounds.width > 0, bounds.height > 0 else { return }
            let pixel = CGPoint(x: point.x * videoSize.width / bounds.width, y: point.y * videoSize.height / bounds.height)
            onInput?(.touch(phase, at: pixel, in: videoSize, time: event))
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            // One finger at a time.
            endScrolling(event.timestamp)
            finger = place(event)
            touch(.down, place(event), event.timestamp)
        }

        override func mouseDragged(with event: NSEvent) {
            guard finger != nil else { return }
            finger = place(event)
            touch(.move, place(event), event.timestamp)
        }

        override func mouseUp(with event: NSEvent) {
            guard finger != nil else { return }
            finger = nil
            touch(.up, place(event), event.timestamp)
        }

        override func scrollWheel(with event: NSEvent) {
            // After the fingers left the trackpad. The phone does this part itself.
            guard onInput != nil, finger == nil, event.momentumPhase.isEmpty else { return }
            // A wheel turns in lines, a trackpad in points.
            let unit: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 24
            let delta = CGVector(dx: event.scrollingDeltaX * unit, dy: event.scrollingDeltaY * unit)
            send(scrolling.scroll(by: delta, pointer: place(event), in: bounds.size), event.timestamp)
            if !event.phase.isDisjoint(with: [.ended, .cancelled]) {
                endScrolling(event.timestamp)
            } else if event.phase.isEmpty {
                wheelEnd?.cancel()
                wheelEnd = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(120))
                    if !Task.isCancelled { self?.endScrolling(ProcessInfo.processInfo.systemUptime) }
                }
            }
        }

        private func endScrolling(_ time: TimeInterval) {
            wheelEnd?.cancel()
            send(scrolling.end(), time)
        }

        private func send(_ steps: [ScrollFinger.Step], _ time: TimeInterval) {
            for step in steps {
                switch step {
                case .down(let point): touch(.down, point, time)
                case .move(let point): touch(.move, point, time)
                case .up(let point): touch(.up, point, time)
                }
            }
        }

        /// None may stay down on the phone after this view is gone.
        private func liftFingers() {
            let now = ProcessInfo.processInfo.systemUptime
            endScrolling(now)
            if let finger { touch(.up, finger, now) }
            finger = nil
        }

        // MARK: - Keyboard

        override func keyDown(with event: NSEvent) {
            guard onInput != nil else { return super.keyDown(with: event) }
            // Shortcuts are for the Mac.
            guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return }
            // Accents, input methods and the keyboard layout work as everywhere on the Mac.
            interpretKeyEvents([event])
        }

        override func doCommand(by selector: Selector) {
            if let key = Self.keys[selector] { onInput?(.key(key)) }
        }

        private static let keys: [Selector: PressKey.Key] = [
            #selector(NSResponder.deleteBackward(_:)): .backspace, #selector(NSResponder.deleteForward(_:)): .delete,
            #selector(NSResponder.insertNewline(_:)): .enter, #selector(NSResponder.insertLineBreak(_:)): .enter,
            #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)): .enter, #selector(NSResponder.insertTab(_:)): .tab,
            #selector(NSResponder.moveLeft(_:)): .left, #selector(NSResponder.moveRight(_:)): .right,
            #selector(NSResponder.moveUp(_:)): .up, #selector(NSResponder.moveDown(_:)): .down,
            #selector(NSResponder.cancelOperation(_:)): .back,
        ]

        /// ⌘V, from the menu too.
        @objc func paste(_ sender: Any?) {
            if let text = NSPasteboard.general.string(forType: .string) { onInput?(.text(text)) }
        }

        func insertText(_ string: Any, replacementRange: NSRange) {
            composing = ""
            let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
            if !text.isEmpty { onInput?(.text(text)) }
        }

        func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
            composing = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        }

        func unmarkText() { composing = "" }
        func hasMarkedText() -> Bool { !composing.isEmpty }
        func markedRange() -> NSRange { composing.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: 0, length: composing.utf16.count) }
        // The Mac doesn't know what is in the phone's text field.
        func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }
        func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
        func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
        func characterIndex(for point: NSPoint) -> Int { NSNotFound }

        /// Where an input method shows its choices: at the bottom of the screen, like the phone's keyboard.
        func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
            window?.convertToScreen(convert(CGRect(x: bounds.midX, y: bounds.maxY - 40, width: 0, height: 20), to: nil)) ?? .zero
        }
    }
}
