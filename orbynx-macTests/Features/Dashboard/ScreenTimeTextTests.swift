import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("ScreenTimeText")
struct ScreenTimeTextTests {
    @Test(arguments: [(0, "0m"), (59, "<1m"), (60, "1m"), (3599, "59m"), (3600, "1h"), (13_320, "3h 42m"), (90_000, "25h")])
    func durations(seconds: Int, text: String) {
        #expect(seconds.durationText == text)
    }

    @Test(arguments: [0, 1, 299, 1800, 3600, 3601, 7200, 21_500, 86_400, 90_000])
    func theScaleCoversTheDataWithFewRoundMarks(longest: Int) {
        let scale = DurationScale(longest: longest)
        #expect(scale.top >= Double(longest) && scale.top > 0)
        #expect((2...5).contains(scale.marks.count))
        #expect(scale.marks.first == 0)
        #expect(scale.marks.allSatisfy { $0.truncatingRemainder(dividingBy: 300) == 0 })
    }

    @Test func theDateIsThePhonesDayInAnyTimeZone() throws {
        let day = ScreenTime.Day(date: "2026-12-23", seconds: 0, hours: [], apps: [])
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: try #require(day.day))
        #expect(parts == DateComponents(year: 2026, month: 12, day: 23))
        #expect(day.title(isToday: true) == "Today")
    }
}
