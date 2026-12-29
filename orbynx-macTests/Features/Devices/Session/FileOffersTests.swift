import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// An offer of files in one session, without a network.
@Suite("FileOffers", .timeLimit(.minutes(1)))
final class FileOffersTests {
    private let outbox = Outbox()
    private let offers: FileOffers
    private var running: Task<Void, Never>?

    init() {
        offers = FileOffers(outbox: outbox)
        running = Task { [offers] in await offers.run() }
    }

    deinit { running?.cancel() }

    private func next() async throws -> PeerMessage.Content {
        var items = outbox.items.makeAsyncIterator()
        let item = try #require(await items.next(isolation: #isolation))
        item.onSent?()
        return item.message
    }

    /// Two files that never end.
    private func files(_ id: Int64) -> OfferedFiles {
        OfferedFiles(offer: .init(id: id, files: 2, size: 9, title: "a")) { request, send in
            while await send(.fileData(.init(id: request.id, content: Data([UInt8(request.offered.number)])))) {}
        }
    }

    private func start(_ id: Int64) -> Task<OfferEnd, Never> {
        Task { await withCheckedContinuation { offers.start(files(id), $0) } }
    }

    @Test func thePhoneCollectsTheFilesAndEndsTheOffer() async throws {
        let end = start(7)
        #expect(try await next() == .offerFiles(files(7).offer))
        #expect(try offers.handle(.downloadFile(.init(id: 1, offer: 7, number: 2, offset: 0))))
        #expect(try await next() == .fileData(.init(id: 1, content: Data([2]))))
        #expect(try offers.handle(.offerEnded(.init(id: 6, reason: .declined))), "an older one is ignored")
        #expect(try offers.handle(.offerEnded(.init(id: 7, reason: .complete, skipped: 1))))
        #expect(await end.value == .complete(skipped: 1))
    }

    @Test func afterAWithdrawalNothingMoreIsSent() async throws {
        let end = start(7)
        _ = try await next()
        _ = try offers.handle(.downloadFile(.init(id: 1, offer: 7, number: 1, offset: 0)))
        _ = try await next()
        offers.withdraw(7)
        offers.withdraw(7)
        #expect(await end.value == .withdrawn)
        // A request that was on its way, and the parts before it.
        _ = try offers.handle(.downloadFile(.init(id: 2, offer: 7, number: 1, offset: 0)))
        var withdrawals = 0
        while true {
            let message = try await next()
            if message == .withdrawOffer(.init(id: 7)) { withdrawals += 1 }
            if message == .downloadFailed(.init(id: 2, reason: .notFound)) { break }
        }
        #expect(withdrawals == 1)
    }

    @Test func theEndOfTheSessionIsNoWithdrawal() async throws {
        let end = start(7)
        _ = try await next()
        offers.end()
        #expect(await end.value == .disconnected)
    }

    @Test func leavesTheSharedFilesAlone() throws {
        #expect(try !offers.handle(.downloadFile(.init(id: 1, path: "Work/a", offset: 0))))
        #expect(try !offers.handle(.cancelDownload(.init(id: 1))))
        #expect(try offers.handle(.downloadFile(.init(id: 2, offer: 7, number: 1, offset: 0))))
        #expect(try offers.handle(.cancelDownload(.init(id: 2))))
    }

    @Test func breakingTheContractThrows() async throws {
        let end = start(7)
        _ = try await next()
        for request in [FileDownloadRequest(id: 1, offer: 7, number: 0, offset: 0), .init(id: 1, offer: 7, number: 3, offset: 0), .init(id: 1, offer: 7, number: 1, offset: -1)] {
            #expect(throws: SecureChannelError.self) { try offers.handle(.downloadFile(request)) }
        }
        #expect(throws: SecureChannelError.self) { try offers.handle(.offerEnded(.init(id: 7, reason: .complete, skipped: -1))) }
        offers.end()
        _ = await end.value
    }
}
