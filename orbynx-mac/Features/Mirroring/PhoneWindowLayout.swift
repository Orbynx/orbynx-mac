import CoreGraphics

/// The measures of a phone's own window, in points. The window is a square
/// around the phone, so the phone can turn in it. What is empty is transparent,
/// and clicks go through it.
nonisolated enum PhoneWindowLayout {
    /// Room for the controls on both sides.
    static let margin: CGFloat = 80
    /// The height of the handle above the phone, which moves the window.
    static let handle: CGFloat = 22
    /// Of the phone's long side.
    static let lengths: ClosedRange<CGFloat> = 300...1100
    static let defaultLength: CGFloat = 560

    static func metrics(_ shape: ScreenShape, length: CGFloat) -> PhoneMetrics {
        PhoneMetrics(shape: shape, fitting: CGSize(width: length, height: length))
    }

    /// - Parameter visible: the screen without the menu bar and the Dock.
    static func length(_ wanted: CGFloat, in visible: CGRect) -> CGFloat {
        let largest = max(lengths.lowerBound, min(lengths.upperBound, visible.height - handle))
        return min(max(wanted, lengths.lowerBound), largest)
    }

    static func window(center: CGPoint, length: CGFloat) -> CGRect {
        let side = length + 2 * margin
        return CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    /// Where the handle can be pressed, from the middle of the phone: above it,
    /// and on its upper edge. Turned to the left, the buttons are there, which
    /// keep their place.
    static func handleZone(_ shape: ScreenShape, _ metrics: PhoneMetrics) -> CGRect {
        let top = -metrics.bodySize.height / 2
        let bottom = shape.buttonSide == .minYEdge ? top - metrics.button - 4 : top + metrics.bezel + metrics.rim
        return CGRect(x: -metrics.bodySize.width / 2, y: top - handle, width: metrics.bodySize.width, height: bottom - top + handle)
    }

    /// The nearest height of the phone's middle with which its handle can still be reached.
    static func reachable(y: CGFloat, body: CGSize, in visible: CGRect) -> CGFloat {
        min(max(y, visible.minY - body.height / 2), visible.maxY - handle - body.height / 2)
    }

    /// The nearest place where the whole phone and its handle are visible.
    static func center(_ wanted: CGPoint, body: CGSize, in visible: CGRect) -> CGPoint {
        func fit(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat, _ size: CGFloat) -> CGFloat {
            size >= high - low ? (low + high) / 2 : min(max(value, low + size / 2), high - size / 2)
        }
        return CGPoint(
            x: fit(wanted.x, visible.minX, visible.maxX, body.width), y: fit(wanted.y, visible.minY, visible.maxY - handle, body.height)
        )
    }

    /// The length with which the lower right corner of the phone is at `pointer`
    /// while its upper left one stays. In screen coordinates, where y grows upwards.
    static func length(pointer: CGPoint, topLeft: CGPoint, body: CGSize, length: CGFloat) -> CGFloat {
        guard body.width > 0, body.height > 0 else { return length }
        // Along the diagonal, so that neither direction jumps.
        let (x, y) = (pointer.x - topLeft.x, topLeft.y - pointer.y)
        let scale = (x * body.width + y * body.height) / (body.width * body.width + body.height * body.height)
        return length * max(0, scale)
    }
}
