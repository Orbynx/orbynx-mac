import Foundation
import Observation
import SwiftUI

/// One selectable look: the accent colors and the ink tone that goes with
/// them. Neutrals (canvas, grays, hairlines) and status colors are shared by
/// every palette so states read the same in every theme.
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
    /// Pale tint behind icons and chips.
    let wash: Color
    /// Body text color.
    let ink: Color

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

    /// Every palette, in gallery order. The first is the default.
    static let all: [ThemePalette] = [.obsidian, .emerald, .sapphire, .copper]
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
