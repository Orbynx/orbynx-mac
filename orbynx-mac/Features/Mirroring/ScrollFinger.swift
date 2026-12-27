import CoreGraphics

/// Turns scrolling over the phone's screen into a finger that drags there.
/// Android moves its lists on by itself after that, so the Mac's own momentum
/// is left out.
///
/// - The finger goes down only once it is clear that the user scrolls. Otherwise
///   a tiny movement would be a tap, and press whatever is there.
/// - It goes down away from the edges, where Android has gestures of its own.
///
/// In points of the view, where y grows downwards.
nonisolated struct ScrollFinger {
    enum Step: Equatable {
        case down(CGPoint), move(CGPoint), up(CGPoint)
    }

    /// Where the finger is, while it is down.
    private(set) var place: CGPoint?
    /// What was scrolled while the finger is not down yet.
    private var waiting = CGVector.zero

    /// Of the short side. About 16 dp, and Android takes less than 8 dp for a tap.
    static let least: CGFloat = 0.04
    /// Of each side, where the finger doesn't go down.
    static let margin: CGFloat = 0.14

    /// - Parameters:
    ///   - delta: as `NSEvent` gives it: positive moves the content down or right.
    ///   - pointer: where the user wants to scroll.
    ///   - space: the size of the screen.
    mutating func scroll(by delta: CGVector, pointer: CGPoint, in space: CGSize) -> [Step] {
        guard space.width > 0, space.height > 0 else { return [] }
        var steps: [Step] = []
        if let from = place {
            let to = CGPoint(x: from.x + delta.dx, y: from.y + delta.dy)
            if to == from { return [] }
            if Self.contains(to, space) {
                place = to
                return [.move(to)]
            }
            // It has reached the edge. Like a real finger, it starts again.
            steps = end()
        }
        waiting = CGVector(dx: waiting.dx + delta.dx, dy: waiting.dy + delta.dy)
        guard hypot(waiting.dx, waiting.dy) >= Self.least * min(space.width, space.height) else { return steps }
        let from = CGPoint(x: Self.inside(pointer.x, space.width), y: Self.inside(pointer.y, space.height))
        let to = CGPoint(x: min(max(0, from.x + waiting.dx), space.width), y: min(max(0, from.y + waiting.dy), space.height))
        (place, waiting) = (to, .zero)
        return steps + [.down(from), .move(to)]
    }

    mutating func end() -> [Step] {
        waiting = .zero
        guard let place else { return [] }
        self.place = nil
        return [.up(place)]
    }

    private static func inside(_ value: CGFloat, _ length: CGFloat) -> CGFloat { min(max(margin * length, value), (1 - margin) * length) }

    private static func contains(_ point: CGPoint, _ space: CGSize) -> Bool {
        (0...space.width).contains(point.x) && (0...space.height).contains(point.y)
    }
}
