import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// What a phone may send about its texts, and what this Mac may ask for.
@Suite("TextMessages")
struct TextMessagesTests {
    @Test(arguments: [
        ("+1 (555) 010-0123", "+15550100123"), ("0170/123 45.67", "01701234567"), ("112", "112"), ("\u{00A0}555‑0100 ", "5550100"),
        (String(repeating: "1", count: 20), String(repeating: "1", count: 20)),
        ("12", nil), ("", nil), ("+", nil), ("Maya", nil), ("555 0100 Maya", nil), ("555+0100", nil), ("++5550100", nil), ("*100#", nil),
        ("٥٥٥٠١٠٠", nil), (String(repeating: "1", count: 21), nil),
    ] as [(String, String?)])
    func readsAPhoneNumber(text: String, number: String?) {
        #expect(SendTextRequest.number(from: text) == number)
    }

    @Test func aTextToSendMustFitTheContract() {
        #expect(SendTextRequest(request: 1, to: "+15550100", text: String(repeating: "ä", count: 1_600)).isValid)
        for (number, text) in [("+15550100", ""), ("+15550100", " \n"), ("+1 5550100", "a"), ("12", "a"), ("123", String(repeating: "a", count: 1_601))] {
            #expect(!SendTextRequest(request: 1, to: number, text: text).isValid, "\(number)")
        }
    }

    private func conversation(
        id: String = "3", recipients: [Conversation.Recipient] = [.init(number: "123", name: "Maya")], text: String = "Hi", time: Int64 = 1, unread: Int32 = 0
    ) -> Conversation {
        .init(id: id, recipients: recipients, text: .init(id: "1", text: text, time: time, mine: false), unread: unread, canReply: true)
    }

    @Test func aConversationMustFitTheContract() {
        #expect(conversation().isValid)
        #expect(conversation(text: "").isValid && conversation(text: String(repeating: "ä", count: 4_000)).isValid)
        #expect(conversation(recipients: Array(repeating: .init(number: "1"), count: 20)).isValid)

        #expect(!conversation(id: "").isValid && !conversation(id: String(repeating: "a", count: 65)).isValid)
        #expect(!conversation(recipients: []).isValid && !conversation(recipients: Array(repeating: .init(number: "1"), count: 21)).isValid)
        #expect(!conversation(recipients: [.init(number: "")]).isValid && !conversation(recipients: [.init(number: "1", name: "")]).isValid)
        #expect(!conversation(recipients: [.init(number: "1", name: String(repeating: "a", count: 101))]).isValid)
        #expect(!conversation(text: String(repeating: "a", count: 4_001)).isValid)
        #expect(!conversation(time: -1).isValid && !conversation(time: 253_402_300_800).isValid)
        #expect(!conversation(unread: -1).isValid)
        #expect(!ConversationList(id: 1, page: .init(items: [conversation(), conversation(id: "")], total: 2)).isValid)
    }

    @Test func aContactMustFitTheContract() {
        #expect(PhoneContact(name: "Maya", number: "+1 555-0100", type: "Mobile").isValid && PhoneContact(name: "Maya", number: "1").isValid)
        #expect(!PhoneContact(name: "", number: "1").isValid && !PhoneContact(name: "Maya", number: "").isValid)
        #expect(!PhoneContact(name: "Maya", number: "1", type: "").isValid)
        #expect(!ContactList(id: 1, page: .init(items: [.init(name: "", number: "1")], total: 1)).isValid)
    }
}
