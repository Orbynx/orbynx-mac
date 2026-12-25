import SwiftUI

/// Puts views next to each other, and goes on in a new line when one is full.
/// The last view fills what is left of its line.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    /// The least that the last view needs. Otherwise it gets a line of its own.
    var lastWidth: CGFloat = 130

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        return CGSize(width: width, height: frames(for: subviews, in: width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(for: subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(for subviews: Subviews, in width: CGFloat) -> [CGRect] {
        Self.frames(sizes: subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)) }, in: width, spacing: spacing, lastWidth: lastWidth)
    }

    static func frames(sizes: [CGSize], in width: CGFloat, spacing: CGFloat, lastWidth: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var (x, y, lineHeight): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        for (index, size) in sizes.enumerated() {
            let isLast = index == sizes.count - 1
            let needed = min(isLast ? lastWidth : size.width, width)
            if x > 0, x + needed > width {
                (x, y, lineHeight) = (0, y + lineHeight + spacing, 0)
            }
            let frame = CGRect(x: x, y: y, width: isLast ? width - x : needed, height: size.height)
            frames.append(frame)
            x = frame.maxX + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return frames
    }
}
