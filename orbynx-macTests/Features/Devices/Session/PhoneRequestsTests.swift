import Foundation
import OrbynxProtocol
import SwiftProtobuf
import Synchronization
import Testing
@testable import orbynx_mac

/// What a phone asks this Mac for, without a network.
@Suite("PhoneRequests", .timeLimit(.minutes(1)))
final class PhoneRequestsTests {
    private let outbox = Outbox()
    private let now = Mutex(ComputerState.with { ($0.access, $0.processorLoad) = (true, 10) })
    private var running: Task<Void, Never>?

    deinit { running?.cancel() }

    private func start(read: @escaping @Sendable (FileDownloadRequest, (PeerMessage.Content) async -> Bool) async -> Void = MacSharing.nothing.read) -> PhoneRequests {
        let sharing = MacSharing(
            state: { [now = self] in now.now.withLock { $0 } },
            list: { .files(.init(id: $0.id, page: .init(items: [], total: 0))) }, read: read
        )
        let requests = PhoneRequests(sharing: sharing, outbox: outbox, interval: .milliseconds(20))
        running = Task { await requests.run() }
        return requests
    }

    private func next() async throws -> PeerMessage.Content {
        var items = outbox.items.makeAsyncIterator()
        let item = try #require(await items.next(isolation: #isolation))
        item.onSent?()
        return item.message
    }

    @Test func aPhoneThatDoesNotAskHearsNothing() async throws {
        let requests = start()
        try await Task.sleep(for: .milliseconds(100))
        #expect(try requests.handle(.listFiles(.init(id: 1, path: "", page: .init()))))
        #expect(try await next() == .files(.init(id: 1, page: .init(items: [], total: 0))), "and no state before it")
    }

    @Test func sendsWhatChangedAndEverythingWhileSomeoneLooks() async throws {
        let requests = start()
        _ = try requests.handle(.watchComputer(.init()))
        guard case .computerState(let first) = try await next() else { return #expect(Bool(false)) }
        #expect(first.processorLoad == 10)
        // The load alone is no news in the background, but a shared folder is.
        now.withLock { $0.processorLoad = 20 }
        try await Task.sleep(for: .milliseconds(100))
        now.withLock { $0.sharesFiles = true }
        guard case .computerState(let second) = try await next() else { return #expect(Bool(false)) }
        #expect(second.sharesFiles && second.processorLoad == 20)
        _ = try requests.handle(.watchComputer(.with { $0.live = true }))
        _ = try await next()
        now.withLock { $0.processorLoad = 30 }
        guard case .computerState(let third) = try await next() else { return #expect(Bool(false)) }
        #expect(third.processorLoad == 30)
    }

    @Test func breakingTheContractThrows() throws {
        let requests = PhoneRequests(sharing: .nothing, outbox: outbox)
        #expect(throws: SecureChannelError.self) { try requests.handle(.listFiles(.init())) }
        #expect(try requests.handle(.downloadFile(.init(id: 1, path: "a", offset: 0))))
        #expect(throws: SecureChannelError.self, "an id twice") { try requests.handle(.downloadFile(.init(id: 1, path: "a", offset: 0))) }
        for id in 2...16 { #expect(try requests.handle(.downloadFile(.init(id: Int32(id), path: "a", offset: 0)))) }
        #expect(throws: SecureChannelError.self, "one too many") { try requests.handle(.downloadFile(.init(id: 17, path: "a", offset: 0))) }
        #expect(try requests.handle(.cancelDownload(.init(id: 3))))
        #expect(try requests.handle(.downloadFile(.init(id: 17, path: "a", offset: 0))))
        #expect(try !requests.handle(.ping(.init())))
    }

    /// Otherwise a slow network would fill the memory with the whole file.
    @Test func readsOnlyAFewPartsAhead() async throws {
        let read = Mutex(0)
        let requests = start { request, send in
            for index in 0..<50 {
                guard await send(.fileData(.init(id: request.id, content: Data([UInt8(index)])))) else { return }
                read.withLock { $0 += 1 }
            }
            _ = await send(.fileEnd(.init(id: request.id)))
        }
        _ = try requests.handle(.downloadFile(.init(id: 1, path: "a", offset: 0)))
        try await eventually("four wait") { read.withLock { $0 } == 4 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(read.withLock { $0 } == 4, "and no more")
        for index in 0..<50 { #expect(try await next() == .fileData(.init(id: 1, content: Data([UInt8(index)])))) }
        #expect(try await next() == .fileEnd(.init(id: 1)))
        #expect(try requests.handle(.downloadFile(.init(id: 1, path: "a", offset: 0))), "the id is free again")
    }

    @Test func aCancelledFileMakesRoomForTheNext() async throws {
        let requests = start { request, send in
            while await send(.fileData(.init(id: request.id, content: Data([1])))) {
                if request.id == 2 { return }
            }
        }
        _ = try requests.handle(.downloadFile(.init(id: 1, path: "a", offset: 0)))
        _ = try requests.handle(.downloadFile(.init(id: 2, path: "b", offset: 0)))
        _ = try await next()
        _ = try requests.handle(.cancelDownload(.init(id: 1)))
        while true {
            if try await next() == .fileData(.init(id: 2, content: Data([1]))) { return }
        }
    }
}
