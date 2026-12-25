import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("PagedList", .timeLimit(.minutes(1)))
struct PagedListTests {
    private let phone = FakeTexts()

    /// Eleven texts, the newest first, in pages of four.
    private func list() -> PagedList<TextMessage> {
        phone.texts["1"] = (0..<11).map { FakeTexts.text("\($0)") }
        let source = phone.source
        return PagedList(pageSize: 4) { page throws(FileListError) in try await source.texts("phone", "1", page) }
    }

    @Test func loadsOnePageAfterTheOther() async {
        let list = list()
        #expect(list.status == .waiting && phone.requests.isEmpty)
        list.loadMore() // Nothing to continue yet.
        list.reload()
        #expect(list.status == .loading)
        await list.finish()
        #expect(list.status == .loaded && list.items.map(\.id) == ["0", "1", "2", "3"] && list.hasMore)
        list.loadMore()
        list.loadMore() // Asked for already.
        await list.finish()
        list.loadMore()
        await list.finish()
        #expect(list.items.count == 11 && !list.hasMore)
        list.loadMore()
        #expect(phone.requests == ["texts 1", "texts 1 @4", "texts 1 @8"])
    }

    @Test func reloadsAsFarAsItWasLoaded() async {
        let list = list()
        list.reload()
        await list.finish()
        list.loadMore()
        await list.finish()
        phone.texts["1"]?.insert(FakeTexts.text("new"), at: 0)
        list.reload()
        #expect(list.items.count == 8 && list.status == .loaded, "the old ones stay visible")
        await list.finish()
        #expect(list.items.map(\.id) == ["new"] + (0..<7).map(String.init))
    }

    /// The end of the list asks only once, so the page must come anyway.
    @Test func aPageThatAReloadInterruptsIsLoadedAfterIt() async {
        let list = list()
        list.reload()
        await list.finish()
        list.loadMore()
        list.reload()
        await list.finish()
        #expect(list.items.count == 8)
        list.reload()
        list.loadMore()
        await list.finish()
        #expect(list.items.count == 11)
    }

    /// The answer may be older than the change.
    @Test func aChangeWhileItLoadsLoadsItOnceMore() async {
        let list = list()
        list.reload()
        try? await Task.sleep(for: .milliseconds(1))
        for _ in 0..<5 { list.reload() }
        await list.finish()
        #expect(phone.requests == ["texts 1", "texts 1"])

        phone.failure = .timedOut
        let failing = self.list()
        failing.reload()
        failing.reload()
        phone.failure = nil
        await failing.finish()
        #expect(failing.status == .loaded)
    }

    @Test func afterAFailureTheLastOnesStay() async {
        let list = list()
        phone.failure = .timedOut
        list.reload()
        await list.finish()
        #expect(list.status == .failed(.timedOut) && list.items.isEmpty)

        phone.failure = nil
        list.reload()
        await list.finish()
        phone.failure = .timedOut
        list.reload()
        await list.finish()
        #expect(list.status == .loaded && list.items.count == 4)
        list.loadMore()
        await list.finish()
        #expect(list.couldNotLoadMore && list.items.count == 4)

        phone.failure = .noAccess
        list.reload()
        await list.finish()
        #expect(list.status == .failed(.noAccess) && list.items.isEmpty, "not without the access")
    }

    @Test func loadsUntilAnItemIsThere() async {
        let list = list()
        list.reload()
        #expect(await list.load(until: "9"))
        #expect(list.items.count == 11)
        #expect(await list.load(until: "gone") == false)

        let short = self.list()
        short.reload()
        #expect(await short.load(until: "9", maxPages: 1) == false, "it gives up")
        #expect(short.items.count == 8)
    }
}
