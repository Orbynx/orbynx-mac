import SwiftUI

/// The measures of a drawn phone around a screen, in points.
nonisolated struct PhoneMetrics: Equatable {
    /// Of the screen.
    let screen: CGSize
    let cornerRadius: CGFloat
    /// The black border between the screen and the metal.
    let bezel: CGFloat
    let rim: CGFloat
    /// How far the buttons stand out.
    let button: CGFloat
    /// Points for each pixel of the video.
    let scale: CGFloat

    var bodySize: CGSize { CGSize(width: screen.width + 2 * (bezel + rim), height: screen.height + 2 * (bezel + rim)) }

    /// The largest phone with this screen that fits in `space`.
    init(shape: ScreenShape, fitting space: CGSize) {
        // Everything grows with the short side, so the phone doesn't change when it is turned.
        let short = min(shape.size.width, shape.size.height)
        let (bezel, rim, button) = (short * 0.026, short * 0.013, short * 0.009)
        let border = 2 * (bezel + rim + button)
        let scale = max(0.01, min(space.width / (shape.size.width + border), space.height / (shape.size.height + border)))
        self.scale = scale
        screen = CGSize(width: shape.size.width * scale, height: shape.size.height * scale)
        // Also a screen with square corners gets a little.
        cornerRadius = max(shape.cornerRadius, short * 0.03) * scale
        (self.bezel, self.rim, self.button) = (bezel * scale, rim * scale, button * scale)
    }
}

/// A phone of glass and metal around `content`, which fills its screen.
struct PhoneFrame<Content: View>: View {
    let shape: ScreenShape
    let metrics: PhoneMetrics
    /// Light from the screen falls on what is around the phone.
    var isLit = false
    /// In its own window. A click on a wide shadow would not reach the app behind it.
    var isFloating = false
    @ViewBuilder var content: Content

    var body: some View {
        let outer = rounded(metrics.bezel + metrics.rim)
        ZStack {
            buttons
            outer
                .fill(Self.metal)
                .overlay(outer.strokeBorder(.white.opacity(0.35), lineWidth: 0.6))
                .overlay(outer.inset(by: metrics.rim * 0.55).stroke(.black.opacity(0.35), lineWidth: 0.6))
            rounded(metrics.bezel).fill(.black).padding(metrics.rim)
            ZStack(alignment: .topLeading) {
                content.frame(width: metrics.screen.width, height: metrics.screen.height)
                ForEach(Array(shape.cutouts.enumerated()), id: \.offset) { _, hole in lens(hole) }
            }
            .frame(width: metrics.screen.width, height: metrics.screen.height)
            .clipShape(rounded(0))
        }
        .frame(width: metrics.bodySize.width, height: metrics.bodySize.height)
        .background {
            outer.fill(.black)
                .shadow(color: .black.opacity(isFloating ? 0.35 : Theme.isDark ? 0.7 : 0.20), radius: isFloating ? 9 : 28, y: isFloating ? 5 : 20)
                .shadow(color: .black.opacity(isFloating ? 0 : Theme.isDark ? 0.5 : 0.16), radius: 6, y: 3)
        }
        .background {
            // A gradient, not a blur, which would cost time in every frame of the video.
            let glow = Theme.isDark ? Theme.primary : Theme.highlight
            EllipticalGradient(colors: [glow, glow.opacity(0.5), glow.opacity(0.12), .clear], endRadiusFraction: 0.5)
                .frame(width: metrics.bodySize.width + 340, height: metrics.bodySize.height + 160)
                .opacity(isFloating ? 0 : isLit ? (Theme.isDark ? 0.42 : 0.50) : 0.16)
                .accessibilityHidden(true)
        }
    }

    /// All corners have the same center, so the border is even.
    private func rounded(_ distance: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.cornerRadius + distance, style: .continuous)
    }

    private static var metal: LinearGradient {
        LinearGradient(stops: [
            .init(color: Color(hex: 0x8E9096), location: 0), .init(color: Color(hex: 0x4A4C52), location: 0.18),
            .init(color: Color(hex: 0x6D6F76), location: 0.5), .init(color: Color(hex: 0x3A3C41), location: 0.82),
            .init(color: Color(hex: 0x83858B), location: 1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The camera covers a part of the real screen, so it covers the video too.
    private func lens(_ hole: CGRect) -> some View {
        let size = CGSize(width: hole.width * metrics.scale, height: hole.height * metrics.scale)
        return Capsule()
            .fill(.black)
            .overlay {
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0x27304A), Color(hex: 0x0A0C12)], center: .init(x: 0.38, y: 0.34), startRadius: 0, endRadius: min(size.width, size.height) * 0.34))
                    .frame(width: min(size.width, size.height) * 0.52)
            }
            .frame(width: size.width, height: size.height)
            .offset(x: hole.minX * metrics.scale, y: hole.minY * metrics.scale)
            .accessibilityHidden(true)
    }

    // MARK: - Buttons

    /// The volume and the power button, half behind the body.
    private var buttons: some View {
        let long = max(metrics.bodySize.width, metrics.bodySize.height)
        return ZStack {
            key(length: long * 0.125, at: -long * 0.19)
            key(length: long * 0.07, at: -long * 0.055)
        }
        .accessibilityHidden(true)
    }

    private func key(length: CGFloat, at position: CGFloat) -> some View {
        let thickness = metrics.button * 4
        let (width, height) = (metrics.bodySize.width, metrics.bodySize.height)
        let out = metrics.button - thickness / 2
        // Turned to the left, the top of the phone is on the left. So `position` runs from there.
        let (size, offset): (CGSize, CGSize) = switch shape.buttonSide {
        case .minYEdge: (.init(width: length, height: thickness), .init(width: position, height: -height / 2 - out))
        case .maxYEdge: (.init(width: length, height: thickness), .init(width: -position, height: height / 2 + out))
        default: (.init(width: thickness, height: length), .init(width: width / 2 + out, height: position))
        }
        return RoundedRectangle(cornerRadius: metrics.button, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: 0x7B7D84), Color(hex: 0x3E4046)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size.width, height: size.height)
            .offset(offset)
    }
}
