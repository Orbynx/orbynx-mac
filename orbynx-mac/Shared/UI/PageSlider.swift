import AppKit
import SwiftUI

/// Shows one page at a time. When `id` changes, the new page slides in and the
/// old one out.
///
/// Core Animation moves the finished pages. SwiftUI would draw all of both
/// pages again in each frame, which stutters if they are full.
struct PageSlider<ID: Equatable, Page: View>: NSViewRepresentable {
    let id: ID
    /// The new page comes from the right, otherwise from the left.
    let isForward: Bool
    /// Not in the environment of this view: a page gets all it needs from here.
    @ViewBuilder let page: Page

    func makeNSView(context: Context) -> PageSliderView<ID, Page> { PageSliderView() }

    func updateNSView(_ view: PageSliderView<ID, Page>, context: Context) {
        view.show(page, id: id, isForward: isForward, slides: !context.environment.accessibilityReduceMotion)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: PageSliderView<ID, Page>, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

final class PageSliderView<ID: Equatable, Page: View>: NSView {
    private var id: ID?
    private var host: NSHostingView<Page>?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ page: Page, id newId: ID, isForward: Bool, slides: Bool) {
        if let host, id == newId { return host.rootView = page }
        id = newId

        let next = NSHostingView(rootView: page)
        next.sizingOptions = [] // It is as large as this view.
        next.safeAreaRegions = []
        next.frame = bounds
        next.autoresizingMask = [.width, .height]
        next.wantsLayer = true
        addSubview(next)

        if let old = host {
            let distance: CGFloat = slides ? (isForward ? 40 : -40) : 0
            Self.animate(next, fade: (0, 1), slide: (distance, 0), duration: 0.42)
            // Gone sooner, so that the two are hardly seen through each other.
            Self.animate(old, fade: (1, 0), slide: (0, -distance), duration: 0.24) { old.removeFromSuperview() }
        }
        host = next
    }

    /// A page that leaves can't be clicked any more.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit === self || host.map(hit.isDescendant) == true ? hit : nil
    }

    private static func animate(
        _ view: NSView, fade: (CGFloat, CGFloat), slide: (CGFloat, CGFloat), duration: Double, completion: (() -> Void)? = nil
    ) {
        let animations = [("opacity", fade), ("transform.translation.x", slide)].map { key, values in
            let animation = CABasicAnimation(keyPath: key)
            (animation.fromValue, animation.toValue) = values
            return animation
        }
        let group = CAAnimationGroup()
        group.animations = animations
        group.duration = duration
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
        // Stays at its end until the view is removed.
        group.fillMode = .both
        group.isRemovedOnCompletion = completion == nil
        CATransaction.begin()
        CATransaction.setCompletionBlock(completion)
        view.layer?.add(group, forKey: "slide")
        CATransaction.commit()
    }
}
