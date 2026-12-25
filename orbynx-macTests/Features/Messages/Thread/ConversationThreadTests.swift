import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("ConversationThread", .timeLimit(.minutes(1)))
struct ConversationThreadTests {
    private let phone = FakeTexts()

    private func thread(_ conversation: Conversation = FakeTexts.conversation("1", "+1 555 0100"), texts: [TextMessage] = [FakeTexts.text("10")]) async -> ConversationThread {
        phone.texts["1"] = texts
        let thread = ConversationThread(conversation, deviceId: "phone", source: phone.source, pageSize: 4)
        thread.texts.reload()
        await thread.texts.finish()
        return thread
    }

    private func bubbles(_ thread: ConversationThread) -> [(id: String, bubble: ThreadRow.Bubble)] {
        thread.rows.compactMap { row in if case .bubble(let bubble) = row.content { (row.id, bubble) } else { nil } }
    }

    private func states(_ thread: ConversationThread) -> [ThreadRow.Bubble.State] { bubbles(thread).map(\.bubble.state) }

    @Test func sendsTheDraft() async throws {
        let thread = await thread()
        phone.isSlow = true
        thread.draft = "  On my way \n"
        thread.send()
        #expect(thread.draft.isEmpty && states(thread) == [.done, .sending])
        #expect(bubbles(thread).last?.bubble.text == "On my way")
        phone.isSlow = false
        try await eventually("sent") { states(thread) == [.done, .done] }
        #expect(phone.sent == ["+15550100: On my way"])
    }

    @Test func sendsOnlyWhatMayBeSent() async {
        let thread = await thread()
        #expect(!thread.canSend)
        thread.draft = " \n"
        #expect(!thread.canSend)
        thread.draft = String(repeating: "a", count: 1_603)
        #expect(!thread.canSend && thread.excess == 3)
        thread.send()
        #expect(thread.draft.count == 1_603, "the draft stays")

        let bank = await self.thread(FakeTexts.conversation("1", "AD-MYBANK", canReply: false))
        bank.draft = "Hello?"
        #expect(bank.number == nil && !bank.canSend)
        bank.send()
        #expect(phone.sent.isEmpty)

        let unloaded = ConversationThread(FakeTexts.conversation("1", "123"), deviceId: "phone", source: phone.source)
        unloaded.draft = "Hi"
        #expect(!unloaded.canSend)
    }

    /// Otherwise it is shown twice, or jumps.
    @Test func aTextKeepsItsRowOnceThePhoneListsIt() async throws {
        let thread = await thread()
        phone.isSlow = true
        thread.draft = "Yes  please"
        thread.send()
        let row = try #require(bubbles(thread).last?.id)

        // The phone lists it before the network took it.
        phone.texts["1"]?.insert(FakeTexts.text("11", "Yes please", mine: true, state: .sending), at: 0)
        phone.isSlow = false
        thread.texts.reload()
        await thread.texts.finish()
        try await eventually("sent") { !phone.sent.isEmpty }
        #expect(bubbles(thread).map(\.id) == ["10", row])
        phone.texts["1"]?[0] = FakeTexts.text("11", "Yes please", mine: true)
        thread.texts.reload()
        await thread.texts.finish()
        #expect(bubbles(thread).map(\.id) == ["10", row] && states(thread) == [.done, .done])
    }

    /// "OK" was written before, and old ones come when the user scrolls back.
    @Test func anOlderTextIsNeverTakenForTheNewOne() async throws {
        let texts = (0..<8).map { FakeTexts.text("\(20 - $0)", "OK", mine: true) }
        let thread = await thread(texts: texts)
        thread.draft = "OK"
        thread.send()
        thread.draft = "OK"
        thread.send()
        try await eventually("sent") { phone.sent.count == 2 }
        thread.texts.loadMore()
        await thread.texts.finish()
        #expect(bubbles(thread).count == 10)

        let rows = bubbles(thread).suffix(2).map(\.id)
        phone.texts["1"]?.insert(contentsOf: [FakeTexts.text("22", "OK", mine: true), FakeTexts.text("21", "OK", mine: true)], at: 0)
        thread.texts.reload()
        await thread.texts.finish()
        #expect(thread.texts.items.count == 8 && bubbles(thread).suffix(2).map(\.id) == rows, "in the same order")
        #expect(bubbles(thread).count == 8)
    }

    @Test func aFailedTextCanBeSentAgainOrDismissed() async throws {
        let thread = await thread()
        phone.refused["+15550100"] = .noService
        thread.draft = "One"
        thread.send()
        thread.draft = "Two"
        thread.send()
        try await eventually("failed") { states(thread) == [.done, .failed(.noService), .failed(.noService)] }

        thread.discard(bubbles(thread)[2].id)
        #expect(bubbles(thread).map(\.bubble.text) == ["Hi", "One"])
        phone.refused = [:]
        thread.sendAgain(bubbles(thread)[1].id)
        #expect(states(thread) == [.done, .sending])
        try await eventually("sent") { states(thread) == [.done, .done] }
        #expect(phone.sent.map { $0.suffix(3) } == ["One", "Two", "One"])
    }

    /// The phone lists it as failed, but only the answer says why.
    @Test func aFailedTextThatThePhoneHasKeepsItsReason() async throws {
        let thread = await thread()
        phone.refused["+15550100"] = .refused
        thread.draft = "One"
        thread.send()
        try await eventually("failed") { states(thread).last == .failed(.refused) }
        phone.texts["1"]?.insert(FakeTexts.text("11", "One", mine: true, state: .failed), at: 0)
        thread.texts.reload()
        await thread.texts.finish()
        #expect(states(thread) == [.done, .failed(.refused)])
        thread.discard(try #require(bubbles(thread).last?.id))
        #expect(bubbles(thread).count == 2, "only the phone can delete it")
    }

    @Test func aTextFarBackIsLoadedAndPointedOut() async throws {
        let thread = await thread(texts: (0..<11).map { FakeTexts.text("\(20 - $0)") })
        thread.reveal("11")
        try await eventually("pointed out") { thread.revealed?.row == "11" }
        #expect(thread.texts.items.count == 11 || thread.texts.items.contains { $0.id == "11" })
        let first = thread.revealed
        thread.reveal("11")
        try await eventually("again") { thread.revealed != first }
    }
}
