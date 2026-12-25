import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("MessageBrowser", .timeLimit(.minutes(1)))
struct MessageBrowserTests {
    private let phone = FakeTexts()
    private let browser: MessageBrowser
    private static let ready = DeviceConnections.TextsState(access: true, revision: 1)

    init() {
        phone.conversations = [
            FakeTexts.conversation("1", "+15550100", name: "Maya", text: FakeTexts.text("12", "See you at 7?"), unread: 2),
            FakeTexts.conversation("2", "AD-MYBANK", text: FakeTexts.text("20", "Your code is 123"), canReply: false),
        ]
        phone.texts = ["1": [FakeTexts.text("12", "See you at 7?"), FakeTexts.text("11", "Dinner?")], "2": [FakeTexts.text("20", "Your code is 123")]]
        browser = MessageBrowser(deviceId: "phone", source: phone.source, searchDelay: .milliseconds(5))
    }

    private func load() async {
        browser.update(Self.ready)
        await browser.conversations.finish()
    }

    @Test func nothingIsAskedBeforeThePhoneSpoke() async {
        browser.update(nil)
        #expect(!browser.isReady && browser.conversations.status == .waiting && phone.requests.isEmpty)
        await load()
        #expect(browser.isReady && browser.conversations.items == phone.conversations)
        browser.update(nil)
        #expect(!browser.isReady && browser.conversations.items.count == 2, "the last known ones stay")
    }

    @Test func withoutTheAccessEverythingIsForgotten() async {
        await load()
        browser.open(phone.conversations[0])
        browser.search("code")
        browser.update(.init(access: false, revision: 2))
        #expect(browser.conversations.status == .failed(.noAccess) && browser.conversations.items.isEmpty)
        #expect(browser.thread == nil && browser.query.isEmpty && !browser.isReady)
        await load()
        #expect(browser.conversations.items.count == 2)
    }

    /// Asking again would end the session each time.
    @Test func afterALostConnectionOnlyTheUserAsksAgain() async {
        phone.failure = .disconnected
        await load()
        #expect(browser.conversations.status == .failed(.disconnected))
        await load()
        #expect(phone.requests.count == 1)
    }

    @Test func aChangeLoadsWhatIsShown() async throws {
        await load()
        browser.open(phone.conversations[0])
        let thread = try #require(browser.thread)
        await thread.texts.finish()
        phone.texts["1"]?.insert(FakeTexts.text("13", "Hello?"), at: 0)
        phone.conversations[0] = FakeTexts.conversation("1", "+15550100", name: "Maya B.", text: FakeTexts.text("13", "Hello?"), unread: 3)
        browser.update(.init(access: true, revision: 2))
        await browser.conversations.finish()
        await thread.texts.finish()
        #expect(thread.texts.items.map(\.id) == ["13", "12", "11"])
        #expect(thread.conversation.title == "Maya B.")
    }

    // MARK: - Unread

    /// The phone counts the texts that nobody has read, like the Android app does.
    private func arrived(_ id: String, unread: Int32) {
        phone.texts["1"]?.insert(FakeTexts.text(id), at: 0)
        phone.conversations[0] = FakeTexts.conversation("1", "+15550100", name: "Maya", text: FakeTexts.text(id), unread: unread)
    }

    private func change() async {
        await load()
        await browser.thread?.texts.finish()
    }

    /// The phone has to know it: this Mac forgets it when Orbynx quits.
    @Test func aConversationThatWasViewedIsMarkedAsReadOnThePhone() async {
        browser.setVisible(true)
        await load()
        let maya = phone.conversations[0]
        #expect(browser.unread(in: maya) == 2 && phone.read.isEmpty)
        browser.open(maya)
        #expect(browser.unread(in: maya) == 0, "at once")
        #expect(phone.read.isEmpty, "its texts are not on the screen yet")
        await browser.thread?.texts.finish()
        #expect(phone.read == ["1 up to 12"])

        // The phone says that something changed, which must not go on forever.
        for _ in 0..<3 { await change() }
        #expect(phone.read == ["1 up to 12"])

        phone.conversations[0] = FakeTexts.conversation("1", "+15550100", text: FakeTexts.text("12"), unread: 0)
        await change()
        #expect(browser.unread(in: phone.conversations[0]) == 0 && phone.read.count == 1)
    }

    @Test func aTextThatArrivesInTheOpenConversationIsRead() async {
        browser.setVisible(true)
        await load()
        browser.open(phone.conversations[0])
        await change()
        arrived("13", unread: 1)
        await change()
        #expect(browser.unread(in: phone.conversations[0]) == 0)
        #expect(phone.read == ["1 up to 12", "1 up to 13"])
    }

    /// The conversation is open, but the user is in another app or on another page.
    @Test func aTextThatNobodySeesStaysUnread() async {
        browser.setVisible(true)
        await load()
        browser.open(phone.conversations[0])
        await change()
        browser.setVisible(false)
        arrived("13", unread: 1)
        await change()
        #expect(browser.unread(in: phone.conversations[0]) == 1 && phone.read == ["1 up to 12"])

        browser.setVisible(true)
        #expect(browser.unread(in: phone.conversations[0]) == 0 && phone.read == ["1 up to 12", "1 up to 13"])
    }

    @Test func nothingIsMarkedWithoutUnreadTexts() async {
        browser.setVisible(true)
        await load()
        browser.open(phone.conversations[1])
        await change()
        #expect(phone.read.isEmpty)
    }

    /// The connection may have ended before the phone got it.
    @Test func afterALostConnectionThePhoneIsToldAgain() async {
        browser.setVisible(true)
        await load()
        browser.open(phone.conversations[0])
        await browser.thread?.texts.finish()
        browser.update(nil)
        browser.setVisible(false)
        browser.setVisible(true)
        #expect(phone.read.count == 1, "it can't be told now")
        await change()
        #expect(phone.read == ["1 up to 12", "1 up to 12"])
    }

    /// The text of a result is an old one, but the user sees all of them.
    @Test func aConversationFromTheSearchIsReadUpToItsNewestText() async throws {
        phone.conversations[0] = FakeTexts.conversation("1", "+15550100", name: "Maya", text: FakeTexts.text("12", "See you at 7?"), unread: 2)
        browser.setVisible(true)
        await load()
        browser.search("Maya")
        try await eventually("found") { browser.results != nil }
        let result = FakeTexts.conversation("1", "+15550100", name: "Maya", text: FakeTexts.text("11", "Dinner?"), unread: 2)
        browser.open(result)
        await browser.thread?.texts.finish()
        #expect(browser.unread(in: result) == 0 && phone.read == ["1 up to 12"])
    }

    // MARK: - Search

    @Test func searchesOnceTheUserStopsTyping() async throws {
        await load()
        for text in ["c", "co", "code "] { browser.search(text) }
        #expect(browser.query == "code " && browser.results == nil, "the list stays until something is found")
        try await eventually("found") { browser.results?.items.map(\.id) == ["2"] }
        #expect(phone.requests == ["conversations ", "conversations code"])

        browser.search("nothing")
        try await eventually("nothing found") { browser.results?.status == .loaded && browser.results?.items.isEmpty == true }
        browser.search("  ")
        #expect(browser.results == nil && browser.query.isEmpty)
    }

    @Test func aSearchThatWasEndedShowsNothing() async throws {
        await load()
        phone.isSlow = true
        browser.search("code")
        try await eventually("asked") { phone.requests.last == "conversations code" }
        browser.endSearch()
        phone.isSlow = false
        try await Task.sleep(for: .milliseconds(30))
        #expect(browser.results == nil)
    }

    @Test func aFoundTextIsPointedOut() async throws {
        await load()
        browser.search("code")
        try await eventually("found") { browser.results != nil }
        browser.open(try #require(browser.results?.items.first))
        let thread = try #require(browser.thread)
        try await eventually("pointed out") { thread.revealed?.row == "20" }
        #expect(browser.results != nil, "the search stays")
    }

    // MARK: - Threads and new texts

    @Test func aDraftStaysWithItsConversation() async throws {
        await load()
        browser.open(phone.conversations[0])
        browser.thread?.draft = "Half a thought"
        let maya = try #require(browser.thread)
        browser.open(phone.conversations[1])
        #expect(browser.thread?.draft == "")
        browser.open(phone.conversations[0])
        #expect(browser.thread === maya && maya.draft == "Half a thought")
    }

    @Test func aNewConversationOpensOnceItIsListed() async throws {
        await load()
        browser.sent(to: "+15550199", in: nil)
        #expect(browser.thread == nil)
        phone.conversations.insert(FakeTexts.conversation("3", "+1 555 0199"), at: 0)
        await load()
        #expect(browser.thread?.conversation.id == "3")

        browser.sent(to: "+15550100", in: "1")
        #expect(browser.thread?.conversation.id == "1", "this one is there already")
        await load()
        #expect(browser.thread?.conversation.id == "1")
    }

    /// The user went somewhere else meanwhile.
    @Test func aNewConversationDoesNotOpenOverAnother() async {
        await load()
        browser.sent(to: "+15550199", in: nil)
        browser.open(phone.conversations[1])
        phone.conversations.insert(FakeTexts.conversation("3", "+15550199"), at: 0)
        await load()
        #expect(browser.thread?.conversation.id == "2")
    }
}
