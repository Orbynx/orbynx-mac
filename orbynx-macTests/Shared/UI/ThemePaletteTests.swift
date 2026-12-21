import Foundation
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

    @Test func offersAllFourPalettesWithUniqueIds() {
        #expect(ThemePalette.all.map(\.id) == ["obsidian", "emerald", "sapphire", "copper"])
        #expect(Set(ThemePalette.all.map(\.id)).count == ThemePalette.all.count)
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
}
