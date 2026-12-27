import CoreGraphics
import OrbynxProtocol

/// What a phone's screen looks like, in pixels of its video.
nonisolated struct ScreenShape: Equatable, Sendable {
    let size: CGSize
    let cornerRadius: CGFloat
    /// Where a camera is.
    let cutouts: [CGRect]

    var isLandscape: Bool { size.width > size.height }

    /// Which side of the drawn phone its buttons are on. They are on the right
    /// of an upright one. Turned, the camera shows where its top went.
    var buttonSide: CGRectEdge {
        guard isLandscape else { return .maxXEdge }
        return (cutouts.first?.midX ?? 0) > size.width / 2 ? .maxYEdge : .minYEdge
    }

    /// A phone that has not shown its screen yet.
    static let typical = ScreenShape(
        size: CGSize(width: 1080, height: 2340), cornerRadius: 118, cutouts: [CGRect(x: 505, y: 42, width: 70, height: 70)]
    )
}

nonisolated extension ScreenShape {
    init(_ video: MirrorVideo) {
        size = CGSize(width: Int(video.width), height: Int(video.height))
        cornerRadius = CGFloat(video.cornerRadius)
        cutouts = video.cutouts.map { CGRect(x: Int($0.left), y: Int($0.top), width: Int($0.width), height: Int($0.height)) }
    }
}
