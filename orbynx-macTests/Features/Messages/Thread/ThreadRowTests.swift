import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("ThreadRow")
struct ThreadRowTests {
    /// Noon, so that a few minutes never change the day.
    private let noon = Int64(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12))!.timeIntervalSince1970)

    private func bubble(_ row: ThreadRow?) -> ThreadRow.Bubble? {
        if case .bubble(let bubble) = row?.content { bubble } else { nil }
    }

    @Test func showsTheOldestFirstUnderItsDay() {
        let rows = ThreadRow.rows([
            FakeTexts.text("3", time: noon + 86_400), FakeTexts.text("2", time: noon + 60, mine: true), FakeTexts.text("1", time: noon),
        ])
        #expect(rows.map(\.id) == ["day 1", "1", "2", "day 3", "3"])
        #expect(rows[0].content == .day(Date(timeIntervalSince1970: TimeInterval(noon))))
        #expect(ThreadRow.rows([]).isEmpty)
    }

    @Test func textsInARowBelongTogether() {
        let rows = ThreadRow.rows([
            FakeTexts.text("5", time: noon + 1_000, mine: true), // later
            FakeTexts.text("4", time: noon + 120, mine: true), // someone else
            FakeTexts.text("3", time: noon + 90), FakeTexts.text("2", time: noon + 60), FakeTexts.text("1", time: noon),
        ])
        let bubbles = rows.dropFirst().compactMap(bubble)
        #expect(bubbles.map(\.isFirst) == [true, false, false, true, true])
        #expect(bubbles.map(\.isLast) == [false, false, true, true, true])
    }

    @Test func showsWhatBecameOfAText() {
        let texts = [FakeTexts.text("3", time: noon, mine: true, state: .failed), FakeTexts.text("2", time: noon, mine: true, state: .sending), FakeTexts.text("1", time: noon)]
        var sent = OutgoingText(text: "New", date: Date(timeIntervalSince1970: TimeInterval(noon)), older: [])
        sent.state = .failed(.noService)
        let rows = ThreadRow.rows(texts, outgoing: [sent], ids: ["2": "other"], reasons: ["3": .refused])
        #expect(rows.compactMap { bubble($0)?.state } == [.done, .sending, .failed(.refused), .failed(.noService)])
        #expect(rows.map(\.id) == ["day 1", "1", "other", "3", sent.id.uuidString])
    }
}
