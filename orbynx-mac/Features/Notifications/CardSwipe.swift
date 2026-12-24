import AppKit
import Observation
import SwiftUI

/// Moves the card under the pointer with two fingers on the trackpad, and
/// clears it if it was moved far enough.
@Observable
final class CardSwipe {
    /// The card being moved, and how far.
    private(set) var card: String?
    private(set) var offset: CGFloat = 0

    /// The card under the pointer, if it can be cleared.
    @ObservationIgnored var hovered: String?
    @ObservationIgnored var onClear: (_ id: String) -> Void = { _ in }
    @ObservationIgnored private var gesture = Gesture.none
    @ObservationIgnored private var monitor: Any?

    private enum Gesture {
        /// Nothing yet, scrolling the list, or moving a card.
        case none, scroll, swipe
    }

    /// Far enough to clear it.
    static let threshold: CGFloat = 110

    /// - Returns: whether the list must not scroll with it.
    func scrolled(phase: NSEvent.Phase, momentum: NSEvent.Phase, deltaX: CGFloat, deltaY: CGFloat) -> Bool {
        if !momentum.isEmpty { return gesture == .swipe }
        if phase.contains(.began) || phase.contains(.mayBegin) { gesture = .none }
        if gesture == .none, deltaX != 0 || deltaY != 0 {
            gesture = hovered != nil && deltaX > abs(deltaY) ? .swipe : .scroll
            if gesture == .swipe { card = hovered }
        }
        guard gesture == .swipe, let card else { return gesture == .swipe }
        offset = max(0, offset + deltaX)
        if phase.contains(.ended) || phase.contains(.cancelled) {
            let isFar = offset >= Self.threshold && phase.contains(.ended)
            withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                if isFar { onClear(card) }
                (self.card, offset) = (nil, 0)
            }
        }
        return true
    }

    /// Watches the trackpad while the page is on screen.
    func start(in window: @escaping () -> NSWindow?) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // A mouse wheel has no phases.
            guard let self, event.window === window(), !event.phase.isEmpty || !event.momentumPhase.isEmpty else { return event }
            let isTaken = scrolled(
                phase: event.phase, momentum: event.momentumPhase, deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY
            )
            return isTaken ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        (card, offset, gesture) = (nil, 0, .none)
    }
}

extension View {
    /// Only this is drawn again while a card moves, not what is on it.
    func movable(by swipe: CardSwipe, id: String) -> some View {
        modifier(MovableCard(swipe: swipe, id: id))
    }
}

private struct MovableCard: ViewModifier {
    let swipe: CardSwipe
    let id: String

    func body(content: Content) -> some View {
        let offset = swipe.card == id ? swipe.offset : 0
        content
            .opacity(1 - min(0.55, offset / 400))
            .offset(x: offset)
    }
}
