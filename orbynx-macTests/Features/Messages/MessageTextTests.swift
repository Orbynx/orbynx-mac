import OrbynxProtocol
import SwiftUI
import Testing
@testable import orbynx_mac

@Suite("MessageText")
struct MessageTextTests {
    private let calendar = Calendar.current
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!

    private func age(days: Int, hours: Int = 0) -> String {
        let date = calendar.date(byAdding: DateComponents(day: -days, hour: -hours), to: now)!
        return MessageText.age(of: Int64(date.timeIntervalSince1970), now: now)
    }

    @Test func aConversationHasAShortAge() {
        #expect(age(days: 0, hours: 3) == calendar.date(byAdding: .hour, value: -3, to: now)!.formatted(date: .omitted, time: .shortened))
        #expect(age(days: 0, hours: -1) != "Yesterday", "a clock that is ahead")
        #expect(age(days: 0, hours: 13) == "Yesterday" && age(days: 1) == "Yesterday")
        let days = [3, 40, 400].map { age(days: $0) }
        #expect(Set(days).count == 3 && !days.contains("Yesterday"))
    }

    @Test func aDayHasAHeading() {
        #expect(MessageText.day(now, now: now) == "Today")
        #expect(MessageText.day(now.addingTimeInterval(-86_400), now: now) == "Yesterday")
        #expect(MessageText.day(now.addingTimeInterval(-3 * 86_400), now: now) == now.addingTimeInterval(-3 * 86_400).formatted(.dateTime.weekday(.wide)))
    }

    @Test func anExcerptShowsWhatWasFound() {
        #expect(MessageText.excerpt("One\n\ntwo   three") == "One two three")
        let long = String(repeating: "word ", count: 30) + "Café tonight"
        #expect(MessageText.excerpt(long) == long)
        let excerpt = MessageText.excerpt(long, around: "cafe")
        #expect(excerpt.hasPrefix("…") && excerpt.hasSuffix("Café tonight") && excerpt.count < 40)
        #expect(MessageText.excerpt("A café", around: "cafe") == "A café")
    }

    /// The text comes from strangers.
    @Test func highlightingChangesNothingElse() {
        for text in ["**bold** [link](https://example.com)", "Café", "👩‍💻 maya", ""] {
            #expect(String(MessageText.highlighted(text, "a").characters) == text)
            #expect(MessageText.highlighted(text, "a").runs.allSatisfy { $0.link == nil })
        }
        let found = MessageText.highlighted("See Maya", "maya").runs.filter { $0.foregroundColor != nil }
        #expect(found.count == 1)
        #expect(MessageText.contains("Café", "CAFE") && !MessageText.contains("Café", " "))
    }

    @Test func aConversationIsCalledLikeItsPeople() {
        let text = FakeTexts.text("1")
        let maya = FakeTexts.conversation("1", "+15550100", name: "Maya")
        #expect(maya.title == "Maya" && maya.subtitle == "+15550100")
        let bank = FakeTexts.conversation("2", "AD-MYBANK")
        #expect(bank.title == "AD-MYBANK" && bank.subtitle == nil)
        let group = Conversation(id: "3", recipients: [.init(number: "1", name: "Maya"), .init(number: "555")], text: text, unread: 0, canReply: false)
        #expect(group.title.contains("Maya") && group.title.contains("555") && group.subtitle == "2 people")
    }

    @Test(arguments: [("Maya Chen", "MC"), ("maya", "M"), ("Ana de la Cruz", "AC"), ("+15550100", nil), ("", nil), (nil, nil), ("Émile 2", "É")] as [(String?, String?)])
    func aContactHasInitials(name: String?, initials: String?) {
        #expect(ContactAvatar.initials(of: name) == initials)
    }

    /// The last view of a line of chips is the field to type in.
    @Test func chipsGoOnInANewLine() {
        let chip = CGSize(width: 100, height: 28)
        func frames(_ count: Int) -> [CGRect] {
            FlowLayout.frames(sizes: Array(repeating: chip, count: count) + [CGSize(width: 10, height: 28)], in: 300, spacing: 6, lastWidth: 90)
        }
        #expect(frames(0) == [CGRect(x: 0, y: 0, width: 300, height: 28)])
        #expect(frames(1).last == CGRect(x: 106, y: 0, width: 194, height: 28))
        #expect(frames(2).last == CGRect(x: 0, y: 34, width: 300, height: 28), "too little room is left")
        #expect(frames(3)[2] == CGRect(x: 0, y: 34, width: 100, height: 28))
        #expect(FlowLayout.frames(sizes: [CGSize(width: 900, height: 28), chip], in: 300, spacing: 6, lastWidth: 90)[0].width == 300)
    }
}
