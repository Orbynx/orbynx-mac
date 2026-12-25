import AppKit
import SwiftUI

/// An image that fits its place. Pinch or double-click to zoom in, and scroll
/// to move it. `NSScrollView` brings all of that.
struct ZoomableImage: NSViewRepresentable {
    let image: CGImage

    func makeNSView(context: Context) -> ZoomableImageView { ZoomableImageView() }

    func updateNSView(_ view: ZoomableImageView, context: Context) { view.show(image) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ZoomableImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

final class ZoomableImageView: NSScrollView {
    private let imageView = NSImageView()
    private var shown: CGImage?

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        allowsMagnification = true
        (minMagnification, maxMagnification) = (1, 8)
        scrollerStyle = .overlay
        (hasVerticalScroller, hasHorizontalScroller) = (false, false)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        documentView = imageView
        let doubleClick = NSClickGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleClick.numberOfClicksRequired = 2
        addGestureRecognizer(doubleClick)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The whole photo replaces its thumbnail without changing the zoom.
    func show(_ image: CGImage) {
        guard image !== shown else { return }
        shown = image
        imageView.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    /// Without zoom, the image is as large as its place.
    override func layout() {
        super.layout()
        if imageView.frame.size != contentView.frame.size { imageView.frame = CGRect(origin: .zero, size: contentView.frame.size) }
    }

    @objc private func toggleZoom(_ click: NSClickGestureRecognizer) {
        animator().setMagnification(magnification > 1.01 ? 1 : 3, centeredAt: click.location(in: contentView))
    }
}
