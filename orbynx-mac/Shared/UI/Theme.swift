import SwiftUI

/// Colors, gradients and type used across the app. The app is light-only:
/// a white canvas with neutral grays, plus the accent and ink of the
/// palette the user picked (`ThemeStore`).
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

    /// The dashboard's hero. It starts with the darker color, so white text on
    /// the left is easy to read in every palette.
    static var hero: AnyShapeStyle {
        AnyShapeStyle(LinearGradient(
            colors: [palette.secondary.mix(with: .black, by: 0.12), palette.primary.mix(with: .black, by: 0.12)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        ))
    }

    // MARK: Neutrals and status (the same in every theme)

    static let canvas = Color.white
    static let secondaryInk = Color(red: 0.42, green: 0.44, blue: 0.50)
    static let tertiaryInk = Color(red: 0.62, green: 0.63, blue: 0.68)
    static let hairline = Color(red: 0.915, green: 0.92, blue: 0.935)
    static let subtleSurface = Color(red: 0.974, green: 0.976, blue: 0.982)

    static let success = Color(red: 0.06, green: 0.62, blue: 0.42)
    static let warning = Color(red: 0.88, green: 0.50, blue: 0.05)
    static let danger = Color(red: 0.86, green: 0.24, blue: 0.28)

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
    /// The standard white card: rounded, hairline border, layered soft shadow.
    func cardStyle(cornerRadius: CGFloat = 18, elevated: Bool = false) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.canvas)
                .shadow(color: Theme.ink.opacity(elevated ? 0.07 : 0.035), radius: elevated ? 24 : 10, y: elevated ? 12 : 4)
                .shadow(color: Theme.ink.opacity(0.03), radius: 1, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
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
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 38)
                .background(
                    Capsule(style: .continuous)
                        .fill(Theme.accent)
                        .overlay(
                            Capsule(style: .continuous)
                                .fill(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center))
                        )
                        .shadow(color: Theme.primary.opacity(hovering ? 0.38 : 0.26), radius: hovering ? 16 : 10, y: hovering ? 8 : 5)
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
                        .fill(hovering ? Theme.subtleSurface : Theme.canvas)
                )
                .overlay(Capsule(style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}
