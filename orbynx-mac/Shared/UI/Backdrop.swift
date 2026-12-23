import SwiftUI

/// What is behind every page. In dark palettes, their colors glow from two
/// corners, so that the cards seem to float over something. It never moves:
/// it is as large as the window, and would be drawn again in each frame.
struct Backdrop: View {
    /// `nil` follows the selected theme.
    var palette: ThemePalette? = nil

    var body: some View {
        let palette = palette ?? Theme.palette
        GeometryReader { proxy in
            let reach = max(proxy.size.width, proxy.size.height)
            ZStack {
                palette.tones.canvas
                if palette.isDark {
                    glow(palette.primary, opacity: 0.16, center: UnitPoint(x: 0.92, y: 0), radius: reach * 0.62)
                    glow(palette.highlight, opacity: 0.08, center: UnitPoint(x: 0.2, y: 1), radius: reach * 0.5)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, opacity: Double, center: UnitPoint, radius: CGFloat) -> some View {
        RadialGradient(
            stops: [
                .init(color: color.opacity(opacity), location: 0),
                .init(color: color.opacity(opacity * 0.35), location: 0.45),
                .init(color: color.opacity(0), location: 1),
            ],
            center: center, startRadius: 0, endRadius: radius
        )
    }
}
