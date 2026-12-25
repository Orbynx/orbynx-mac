import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("NewMessage", .timeLimit(.minutes(1)))
struct NewMessageTests {
    private let phone = FakeTexts()
    private let maya = PhoneContact(name: "Maya", number: "+1 555-0100", type: "Mobile")
    private let max = PhoneContact(name: "Max", number: "5550101")
    private let message: NewMessage

    init() {
        phone.contacts = [max, maya]
        phone.conversations = [FakeTexts.conversation("1", "+15550100")]
        message = NewMessage(deviceId: "phone", source: phone.source, searchDelay: .milliseconds(5))
    }

    @Test func findsContactsByName() async throws {
        try await eventually("all") { message.contacts.items == [max, maya] }
        message.search("May")
        try await eventually("found") { message.contacts.items == [maya] }
        #expect(phone.requests == ["contacts ", "contacts May"])
        message.addTyped()
        #expect(message.recipients.map(\.title) == ["Maya"] && message.recipients.map(\.number) == ["+15550100"])
        #expect(message.query.isEmpty)
        try await eventually("all again") { message.contacts.items.count == 2 }
    }

    /// Return is faster than the phone.
    @Test func aContactOfAnEarlierSearchIsNotAdded() async throws {
        try await eventually("all") { message.contacts.items.count == 2 }
        message.search("Zoe")
        message.addTyped()
        #expect(message.recipients.isEmpty && message.query == "Zoe")
    }

    @Test func aContactIsAddedAndTakenAway() {
        message.toggle(maya)
        message.toggle(max)
        #expect(message.isAdded(maya.number) && message.recipients.count == 2)
        message.toggle(maya)
        #expect(message.recipients.map(\.title) == ["Max"])
        message.toggle(PhoneContact(name: "Radio", number: "*100#"))
        message.removeLast()
        message.removeLast()
        #expect(message.recipients.isEmpty)
    }

    @Test func aTypedNumberIsAdded() async throws {
        try await eventually("all") { message.contacts.items.count == 2 }
        message.search("555 0199")
        #expect(message.typedNumber == "5550199")
        message.addTyped()
        message.search("555 0199")
        #expect(message.typedNumber == nil, "it is there already")
        message.addTyped()
        message.search("555-0101")
        message.addTyped()
        #expect(message.recipients == [.init(number: "5550199"), .init(number: "5550101", name: "Max")])
        for number in 100..<200 {
            message.search("\(number)")
            message.addTyped()
        }
        #expect(message.isFull && message.recipients.count == NewMessage.maxRecipients)
    }

    @Test func needsSomeoneAndAText() {
        #expect(!message.canSend)
        message.text = " \n"
        message.toggle(maya)
        #expect(!message.canSend)
        message.text = "Hi"
        #expect(message.canSend)
        message.text = String(repeating: "a", count: 1_601)
        #expect(!message.canSend && message.isTooLong)
        message.text = "Hi"
        message.removeLast()
        #expect(!message.canSend)
        message.search("5550199")
        #expect(message.canSend, "a number that was typed counts")
    }

    @Test func everyoneGetsTheirOwnText() async {
        message.toggle(maya)
        message.search("5550199")
        message.text = " Party at 8! "
        let sent = await message.send()
        #expect(sent?.map(\.number) == ["+15550100", "5550199"] && sent?.map(\.conversation) == ["1", nil])
        #expect(phone.sent == ["+15550100: Party at 8!", "5550199: Party at 8!"])
        #expect(!message.isSending)
    }

    /// Nobody may get it twice.
    @Test func onlyThoseWhoDidNotGetItStay() async {
        phone.refused["5550101"] = .noService
        message.toggle(maya)
        message.toggle(max)
        message.text = "Hi"
        #expect(await message.send() == nil)
        #expect(message.recipients.map(\.title) == ["Max"] && message.failures == ["5550101": .noService] && message.sentCount == 1)
        #expect(message.text == "Hi")

        phone.refused = [:]
        #expect(await message.send()?.map(\.number) == ["5550101"])
        #expect(phone.sent == ["+15550100: Hi", "5550101: Hi", "5550101: Hi"] && message.failures.isEmpty)
    }

    @Test func nothingChangesWhileItIsSent() async throws {
        message.toggle(maya)
        message.text = "Hi"
        phone.isSlow = true
        let sending = Task { await message.send()?.count }
        try await eventually("on its way") { !phone.sent.isEmpty }
        message.toggle(max)
        message.remove("+15550100")
        #expect(message.isSending && message.recipients.count == 1 && !message.canSend)
        #expect(await message.send() == nil)
        phone.isSlow = false
        #expect(await sending.value == 1 && phone.sent.count == 1)
    }
}
