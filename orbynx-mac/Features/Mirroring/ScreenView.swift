import AVFoundation
import SwiftUI

/// Shows the pictures of a `ScreenDisplay`. It only shows them: clicks go
/// through it.
struct ScreenView: NSViewRepresentable {
    let display: ScreenDisplay

    func makeNSView(context: Context) -> LayerView { LayerView(display: display) }
    func updateNSView(_ view: LayerView, context: Context) {}

    final class LayerView: NSView {
        private let display: ScreenDisplay

        init(display: ScreenDisplay) {
            self.display = display
            super.init(frame: .zero)
            wantsLayer = true
            // Takes the layer from the view of the last time that the page was open.
            layer?.addSublayer(display.layer)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Not used") }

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
            if window != nil { display.redraw() }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
