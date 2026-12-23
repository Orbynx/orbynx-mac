import Foundation
import SwiftUI
import Testing
@testable import orbynx_mac

@Suite("ThemePalette")
struct ThemePaletteTests {
    /// A private defaults domain per test, so tests never touch the app's
    /// saved theme.
    private func makeDefaults() -> UserDefaults {
        let suite = "orbynx-tests.theme.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// The same ids and order as on Android (`ThemePaletteTest`). They are
    /// saved, so none may be renamed.
    @Test func offersEveryPaletteWithAUniqueId() {
        let light = ["obsidian", "emerald", "sapphire", "copper"]
        let dark = ["eclipse", "graphite", "midnight", "aurora", "nebula", "ember"]
        #expect(ThemePalette.all.map(\.id) == light + dark)
        #expect(ThemePalette.all.filter(\.isDark).map(\.id) == dark)
        #expect(ThemePalette.default == .obsidian)
    }

    @Test func looksUpPalettesById() {
        for palette in ThemePalette.all {
            #expect(ThemePalette.named(palette.id) == palette)
        }
        #expect(ThemePalette.named("violet") == nil)
        #expect(ThemePalette.named(nil) == nil)
    }

    @Test func startsWithDefaultWhenNothingIsSaved() {
        #expect(ThemeStore(defaults: makeDefaults()).palette == .default)
    }

    @Test func fallsBackToDefaultForUnknownSavedId() {
        let defaults = makeDefaults()
        defaults.set("removed-theme", forKey: ThemeStore.defaultsKey)
        #expect(ThemeStore(defaults: defaults).palette == .default)
    }

    @Test func selectionIsSavedAndRestored() {
        let defaults = makeDefaults()
        let store = ThemeStore(defaults: defaults)
        store.select(.copper)

        #expect(store.palette == .copper)
        #expect(defaults.string(forKey: ThemeStore.defaultsKey) == "copper")
        #expect(ThemeStore(defaults: defaults).palette == .copper)
    }

    /// WCAG AA: 4.5 for text, 3 for icons and large shapes.
    @Test(arguments: ThemePalette.all.filter(\.isDark))
    func darkPaletteIsReadable(_ palette: ThemePalette) {
        let tones = palette.tones
        for background in [tones.canvas, tones.surface, tones.subtleSurface, palette.wash] {
            #expect(contrast(palette.ink, background) >= 7)
            #expect(contrast(tones.secondaryInk, background) >= 4.5)
        }
        for color in [tones.tertiaryInk, tones.success, tones.warning, tones.danger] {
            #expect(contrast(color, tones.surface) >= 4.5)
        }
        for accent in [palette.primary, palette.secondary] {
            #expect(contrast(tones.onAccent, accent) >= 4.5)
            #expect(contrast(accent, palette.wash) >= 3)
        }
        // The QR code and the buttons that stay white.
        #expect(contrast(tones.onAccent, .white) >= 12)
    }

    private func contrast(_ first: Color, _ second: Color) -> Double {
        let luminances = [first, second].map { color in
            let color = color.resolve(in: EnvironmentValues())
            return 0.2126 * Double(color.linearRed) + 0.7152 * Double(color.linearGreen) + 0.0722 * Double(color.linearBlue)
        }
        return (luminances.max()! + 0.05) / (luminances.min()! + 0.05)
    }
}
