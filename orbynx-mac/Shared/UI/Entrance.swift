import SwiftUI

extension View {
    /// Fades and lifts the view in once `visible` turns true.
    func entrance(_ visible: Bool, delay: Double) -> some View {
        modifier(EntranceModifier(visible: visible, delay: delay))
    }
}

private struct EntranceModifier: ViewModifier {
    let visible: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 16)
            .animation(.spring(response: 0.6, dampingFraction: 0.86).delay(delay), value: visible)
    }
}
