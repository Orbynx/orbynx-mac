import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// What a Mac accepts from a phone it trusts.
@Suite("ScreenTime")
struct ScreenTimeTests {
    private func day(
        date: String = "2026-12-23", seconds: Int32 = 60, hours: [Int32] = Array(repeating: 0, count: 24), apps: [ScreenTime.App] = []
    ) -> ScreenTime.Day { .init(date: date, seconds: seconds, hours: hours, apps: apps) }

    private func isValid(_ days: ScreenTime.Day...) -> Bool { ScreenTime(access: true, days: days).isValid }
    private func app(_ name: String, id: String = "app", seconds: Int32 = 1) -> ScreenTime.App { .init(id: id, name: name, seconds: seconds) }

    @Test func acceptsWhatAPhoneSends() {
        #expect(ScreenTime(access: false, days: []).isValid)
        #expect(isValid(PeerMessageTests.day, day(date: "2026-12-22", seconds: 25 * 3600)))
        #expect(isValid(day(apps: [app(String(repeating: "📱", count: 40))])))
    }

    @Test(arguments: ["", "2026-13-01", "2026-02-30", "2026-1-1", "26-12-2023", "2026-12-2x", "+026-12-23", "2026/12/23", "2026-12-23T"])
    func refusesBadDates(date: String) {
        #expect(!isValid(day(date: date)))
    }

    @Test func refusesValuesOutOfRange() {
        #expect(!isValid(day(seconds: -1)))
        #expect(!isValid(day(seconds: 25 * 3600 + 1)))
        #expect(!isValid(day(hours: [])))
        #expect(!isValid(day(hours: Array(repeating: 7201, count: 24))))
        #expect(!ScreenTime(access: true, days: (10...17).map { day(date: "2026-12-\($0)") }).isValid)
        #expect(!isValid(day(), day()), "the same day twice")
    }

    @Test func refusesBadApps() {
        #expect(!isValid(day(apps: [app(" ")])))
        #expect(!isValid(day(apps: [app("a\nb")])))
        #expect(!isValid(day(apps: [app(String(repeating: "a", count: 41))])))
        #expect(!isValid(day(apps: [app("a", id: "")])))
        #expect(!isValid(day(apps: [app("a", seconds: -1)])))
        #expect(!isValid(day(apps: [app("a"), app("b")])), "the same app twice")
        #expect(!isValid(day(apps: (0...12).map { app("a", id: "\($0)") })))
    }
}
