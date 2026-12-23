import Foundation
import Observation
import SwiftUI

/// The colors of a palette that are not its accent. Every light palette shares
/// `light`. The status colors are the same in every dark palette, too, so that
/// states read the same in all of them.
nonisolated struct ThemeTones: Equatable, Sendable {
    let isDark: Bool
    /// Behind everything.
    let canvas: Color
    /// Cards and quiet buttons. Lighter than a dark canvas, because shadows
    /// hardly show on it.
    let surface: Color
    let subtleSurface: Color
    let hairline: Color
    let secondaryInk: Color
    let tertiaryInk: Color
    /// Text and icons on the accent gradient.
    let onAccent: Color
    let success: Color
    let warning: Color
    let danger: Color

    static let light = ThemeTones(
        isDark: false,
        canvas: .white,
        surface: .white,
        subtleSurface: Color(red: 0.974, green: 0.976, blue: 0.982),
        hairline: Color(red: 0.915, green: 0.92, blue: 0.935),
        secondaryInk: Color(red: 0.42, green: 0.44, blue: 0.50),
        tertiaryInk: Color(red: 0.62, green: 0.63, blue: 0.68),
        onAccent: .white,
        success: Color(red: 0.06, green: 0.62, blue: 0.42),
        warning: Color(red: 0.88, green: 0.50, blue: 0.05),
        danger: Color(red: 0.86, green: 0.24, blue: 0.28)
    )

    static func dark(
        canvas: UInt32, surface: UInt32, subtleSurface: UInt32, hairline: UInt32,
        secondaryInk: UInt32, tertiaryInk: UInt32, onAccent: UInt32
    ) -> ThemeTones {
        ThemeTones(
            isDark: true,
            canvas: Color(hex: canvas), surface: Color(hex: surface), subtleSurface: Color(hex: subtleSurface),
            hairline: Color(hex: hairline), secondaryInk: Color(hex: secondaryInk), tertiaryInk: Color(hex: tertiaryInk),
            onAccent: Color(hex: onAccent),
            success: Color(hex: 0x3DDC97), warning: Color(hex: 0xFFB454), danger: Color(hex: 0xFF7B83)
        )
    }
}

/// One selectable look: the accent colors, the ink that goes with them, and
/// the tones behind them. The Android app has the same palettes and ids.
nonisolated struct ThemePalette: Identifiable, Equatable, Sendable {
    /// Stable key saved in user defaults. Never rename an existing id.
    let id: String
    let name: String
    let summary: String
    /// Main fill: buttons, the logo core, step badges.
    let primary: Color
    /// Gradient partner of `primary`.
    let secondary: Color
    /// Detail color: third orbit, border sheen.
    let highlight: Color
    /// Tint behind icons and chips.
    let wash: Color
    /// Body text color.
    let ink: Color
    var tones = ThemeTones.light

    var isDark: Bool { tones.isDark }

    // MARK: Light

    static let obsidian = ThemePalette(
        id: "obsidian",
        name: "Obsidian",
        summary: "Near-black with champagne gold",
        primary: Color(hex: 0x1A1C22),
        secondary: Color(hex: 0x3B3E47),
        highlight: Color(hex: 0xC2A06E),
        wash: Color(hex: 0xF6F1E8),
        ink: Color(hex: 0x111318)
    )

    static let emerald = ThemePalette(
        id: "emerald",
        name: "Emerald",
        summary: "Deep green, calm and secure",
        primary: Color(hex: 0x0E7A57),
        secondary: Color(hex: 0x064E3B),
        highlight: Color(hex: 0x34D399),
        wash: Color(hex: 0xE7F4EE),
        ink: Color(hex: 0x0F1A16)
    )

    static let sapphire = ThemePalette(
        id: "sapphire",
        name: "Sapphire",
        summary: "Midnight navy to bright blue",
        primary: Color(hex: 0x2563EB),
        secondary: Color(hex: 0x1E3A8A),
        highlight: Color(hex: 0x38BDF8),
        wash: Color(hex: 0xEAF1FE),
        ink: Color(hex: 0x0B1220)
    )

    static let copper = ThemePalette(
        id: "copper",
        name: "Copper",
        summary: "Warm, earthy and crafted",
        primary: Color(hex: 0xC2612F),
        secondary: Color(hex: 0x8A3A17),
        highlight: Color(hex: 0xE9A46A),
        wash: Color(hex: 0xFBEFE7),
        ink: Color(hex: 0x1C1410)
    )

    // MARK: Dark

    static let eclipse = ThemePalette(
        id: "eclipse",
        name: "Eclipse",
        summary: "True black with a golden corona",
        primary: Color(hex: 0xE6C78F),
        secondary: Color(hex: 0xC49C5E),
        highlight: Color(hex: 0xF9E3B8),
        wash: Color(hex: 0x241E14),
        ink: Color(hex: 0xF6F2EA),
        tones: .dark(
            canvas: 0x000000, surface: 0x0F0F11, subtleSurface: 0x19191C, hairline: 0x2A2A2F,
            secondaryInk: 0xA9A6A1, tertiaryInk: 0x85827D, onAccent: 0x1A1306
        )
    )

    static let graphite = ThemePalette(
        id: "graphite",
        name: "Graphite",
        summary: "Soft gray with cool silver",
        primary: Color(hex: 0xC6D3E3),
        secondary: Color(hex: 0x90A5C0),
        highlight: Color(hex: 0x7FD4EA),
        wash: Color(hex: 0x2B333E),
        ink: Color(hex: 0xEFF2F6),
        tones: .dark(
            canvas: 0x15171B, surface: 0x1E2126, subtleSurface: 0x282C33, hairline: 0x373D46,
            secondaryInk: 0xABB2BD, tertiaryInk: 0x8D94A0, onAccent: 0x11151B
        )
    )

    static let midnight = ThemePalette(
        id: "midnight",
        name: "Midnight",
        summary: "Deep navy with electric blue",
        primary: Color(hex: 0x78AEFF),
        secondary: Color(hex: 0x4F80F2),
        highlight: Color(hex: 0x4FE0F5),
        wash: Color(hex: 0x14274D),
        ink: Color(hex: 0xEAF0FC),
        tones: .dark(
            canvas: 0x070C18, surface: 0x0E1729, subtleSurface: 0x16213A, hairline: 0x24345A,
            secondaryInk: 0x9FAECA, tertiaryInk: 0x7F8FAE, onAccent: 0x040E26
        )
    )

    static let aurora = ThemePalette(
        id: "aurora",
        name: "Aurora",
        summary: "Northern lights over dark pines",
        primary: Color(hex: 0x45E3AC),
        secondary: Color(hex: 0x22B5A5),
        highlight: Color(hex: 0xA894FF),
        wash: Color(hex: 0x0F3029),
        ink: Color(hex: 0xE8F7F1),
        tones: .dark(
            canvas: 0x04100D, surface: 0x0A1B17, subtleSurface: 0x112722, hairline: 0x1F3C35,
            secondaryInk: 0x9ABAB0, tertiaryInk: 0x789A8F, onAccent: 0x02201A
        )
    )

    static let nebula = ThemePalette(
        id: "nebula",
        name: "Nebula",
        summary: "Violet space with a pink glow",
        primary: Color(hex: 0xBC9BFF),
        secondary: Color(hex: 0x8F70F7),
        highlight: Color(hex: 0xFF7FC8),
        wash: Color(hex: 0x2B1E4D),
        ink: Color(hex: 0xF4EFFD),
        tones: .dark(
            canvas: 0x0D0819, surface: 0x171029, subtleSurface: 0x21183B, hairline: 0x372A57,
            secondaryInk: 0xB3A7CC, tertiaryInk: 0x9387AE, onAccent: 0x150730
        )
    )

    static let ember = ThemePalette(
        id: "ember",
        name: "Ember",
        summary: "Glowing coals on warm charcoal",
        primary: Color(hex: 0xFF9F63),
        secondary: Color(hex: 0xF26B40),
        highlight: Color(hex: 0xFFD36B),
        wash: Color(hex: 0x3B2116),
        ink: Color(hex: 0xFCF0E9),
        tones: .dark(
            canvas: 0x120B08, surface: 0x1D1411, subtleSurface: 0x2A1D18, hairline: 0x442F26,
            secondaryInk: 0xC7ADA0, tertiaryInk: 0xA0887C, onAccent: 0x250C02
        )
    )

    /// Every palette, the light ones first. The first is the default.
    static let all: [ThemePalette] = [
        .obsidian, .emerald, .sapphire, .copper,
        .eclipse, .graphite, .midnight, .aurora, .nebula, .ember,
    ]
    static let `default` = all[0]

    static func named(_ id: String?) -> ThemePalette? {
        all.first { $0.id == id }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [primary, secondary], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The palette in use, saved across launches.
///
/// Views read colors through `Theme`, which reads `ThemeStore.shared`.
/// Because the store is `@Observable`, any view that used a themed color
/// redraws when the palette changes.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()
    static let defaultsKey = "orbynx.theme"

    private(set) var palette: ThemePalette
    @ObservationIgnored private let defaults: UserDefaults

    /// An unknown or missing saved id falls back to the default palette.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.palette = ThemePalette.named(defaults.string(forKey: Self.defaultsKey)) ?? .default
    }

    func select(_ palette: ThemePalette) {
        self.palette = palette
        defaults.set(palette.id, forKey: Self.defaultsKey)
    }
}

extension Color {
    /// A color from `0xRRGGBB`.
    nonisolated init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
