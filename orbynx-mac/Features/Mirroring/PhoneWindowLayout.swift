import CoreGraphics

/// The measures of a phone's own window, in points. The window is a square
/// around the phone, so the phone can turn in it. What is empty is transparent,
/// and clicks go through it.
nonisolated enum PhoneWindowLayout {
    /// Room for the controls on both sides.
    static let margin: CGFloat = 80
    /// Of the phone's long side.
    static let lengths: ClosedRange<CGFloat> = 300...1100
    static let defaultLength: CGFloat = 560

    static func metrics(_ shape: ScreenShape, length: CGFloat) -> PhoneMetrics {
        PhoneMetrics(shape: shape, fitting: CGSize(width: length, height: length))
    }

    /// - Parameter visible: the screen without the menu bar and the Dock.
    static func length(_ wanted: CGFloat, in visible: CGRect) -> CGFloat {
        let largest = max(lengths.lowerBound, min(lengths.upperBound, visible.height))
        return min(max(wanted, lengths.lowerBound), largest)
    }

    static func window(center: CGPoint, length: CGFloat) -> CGRect {
        let side = length + 2 * margin
        return CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
    }

    /// The nearest place where the whole phone is visible.
    static func center(_ wanted: CGPoint, body: CGSize, in visible: CGRect) -> CGPoint {
        func fit(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat, _ size: CGFloat) -> CGFloat {
            size >= high - low ? (low + high) / 2 : min(max(value, low + size / 2), high - size / 2)
        }
        return CGPoint(
            x: fit(wanted.x, visible.minX, visible.maxX, body.width), y: fit(wanted.y, visible.minY, visible.maxY, body.height)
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
