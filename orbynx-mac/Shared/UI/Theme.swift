import SwiftUI

/// Colors, gradients and type used across the app. All colors are those of the
/// palette the user picked (`ThemeStore`), which can be light or dark.
enum Theme {
    // MARK: Palette (changes with the selected theme)

    static var palette: ThemePalette { ThemeStore.shared.palette }

    static var ink: Color { palette.ink }
    static var primary: Color { palette.primary }
    static var secondary: Color { palette.secondary }
    static var highlight: Color { palette.highlight }

    static var accent: LinearGradient { palette.gradient }

    /// Soft wash for icon tiles and highlights.
    static var accentWash: LinearGradient {
        LinearGradient(colors: [palette.wash, palette.wash.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The dashboard's hero. White text on it is easy to read in every
    /// palette: the accent of a dark one is bright, so it only tints the hero.
    static var hero: AnyShapeStyle {
        let colors = isDark
            ? [palette.wash.mix(with: palette.primary, by: 0.16), surface]
            : [palette.secondary.mix(with: .black, by: 0.12), palette.primary.mix(with: .black, by: 0.12)]
        return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    // MARK: Tones

    static var isDark: Bool { palette.isDark }
    static var canvas: Color { palette.tones.canvas }
    static var surface: Color { palette.tones.surface }
    static var subtleSurface: Color { palette.tones.subtleSurface }
    static var hairline: Color { palette.tones.hairline }
    static var secondaryInk: Color { palette.tones.secondaryInk }
    static var tertiaryInk: Color { palette.tones.tertiaryInk }
    static var onAccent: Color { palette.tones.onAccent }

    static var success: Color { palette.tones.success }
    static var warning: Color { palette.tones.warning }
    static var danger: Color { palette.tones.danger }

    /// Dark in every palette: for what is on white, such as the QR code.
    static var inkOnWhite: Color { isDark ? palette.tones.onAccent : palette.ink }

    // MARK: Light and shadow

    /// A soft shadow, by its strength on white. On dark surfaces it has to be
    /// much stronger to show at all.
    static func shadow(_ opacity: Double) -> Color {
        isDark ? .black.opacity(min(0.6, opacity * 5)) : ink.opacity(opacity)
    }

    /// A raised surface. In dark palettes, light falls on it from above.
    static var raised: LinearGradient {
        LinearGradient(colors: [isDark ? surface.mix(with: .white, by: 0.045) : surface, surface], startPoint: .top, endPoint: .bottom)
    }

    /// The border of a raised surface.
    static var edge: LinearGradient {
        LinearGradient(colors: [isDark ? hairline.mix(with: .white, by: 0.14) : hairline, hairline], startPoint: .top, endPoint: .bottom)
    }

    // MARK: Type

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    static let title = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13, weight: .regular)
    static let caption = Font.system(size: 11.5, weight: .medium)
    static let mono = Font.system(size: 11.5, weight: .medium, design: .monospaced)
}

extension View {
    /// The standard card: rounded, hairline border, layered soft shadow. In
    /// dark palettes, an elevated one glows.
    func cardStyle(cornerRadius: CGFloat = 18, elevated: Bool = false) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.raised)
                .shadow(color: Theme.isDark && elevated ? Theme.primary.opacity(0.22) : Theme.shadow(elevated ? 0.07 : 0.035), radius: elevated ? 24 : 10, y: elevated ? 12 : 4)
                .shadow(color: Theme.shadow(0.03), radius: 1, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.edge, lineWidth: 1)
        )
    }
}

/// The filled gradient call-to-action.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PrimaryButton(configuration: configuration)
    }

    private struct PrimaryButton: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 18)
                .frame(height: 38)
                .background(
                    Capsule(style: .continuous)
                        .fill(Theme.accent)
                        .overlay(
                            Capsule(style: .continuous)
                                .fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
                        )
                        .shadow(color: Theme.primary.opacity(hovering ? (Theme.isDark ? 0.5 : 0.38) : 0.26), radius: hovering ? 16 : 10, y: Theme.isDark ? 2 : hovering ? 8 : 5)
                )
                .opacity(isEnabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed ? 0.97 : (hovering ? 1.015 : 1))
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.2), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// A quiet, outlined secondary action.
struct SecondaryButtonStyle: ButtonStyle {
    var height: CGFloat = 34
    var isDestructive = false

    func makeBody(configuration: Configuration) -> some View {
        SecondaryButton(configuration: configuration, height: height, isDestructive: isDestructive)
    }

    private struct SecondaryButton: View {
        let configuration: Configuration
        let height: CGFloat
        let isDestructive: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isDestructive ? Theme.danger : Theme.ink)
                .padding(.horizontal, height < 30 ? 11 : 14)
                .frame(height: height)
                .background(
                    Capsule(style: .continuous)
                        .fill(hovering ? Theme.subtleSurface : Theme.surface)
                )
                .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// For buttons that show by themselves that they are disabled. `.plain` would
/// fade them on top of that, until their symbol can't be seen.
struct UndimmedButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1)
    }
}
