import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// The albums of a made-up phone.
@Suite("AlbumBrowser", .timeLimit(.minutes(1)))
final class AlbumBrowserTests {
    private var stored = [album("/recents", .recents, 3), album("/camera", .camera, 2), album("/favorites", .favorites, 0), album("DCIM/Trips", .folder, 1)]
    private var failure: FileListError?
    /// The cursors of the pages that were asked for.
    private var albumRequests: [String?] = []
    private var photoRequests: [String] = []

    /// Keeps the test alive: a request can end after it.
    private lazy var browser = AlbumBrowser(deviceId: "phone", source: PhotoSource(
        albums: { [self] _, page throws(FileListError) in
            albumRequests.append(page.hasCursor ? page.cursor : nil)
            if let failure { throw failure }
            let start = stored.firstIndex { $0.id == page.cursor }.map { $0 + 1 } ?? 0
            let items = Array(stored[start...].prefix(Int(page.limit)))
            return Page(items: items, next: items.last == stored.last ? nil : items.last?.id, total: stored.count)
        },
        list: { [self] _, album, _ throws(FileListError) in
            photoRequests.append(album)
            if let failure { throw failure }
            let count = Int(stored.first { $0.id == album }?.count ?? 0)
            return Page(items: (0..<count).map { Photo(id: "\($0)", path: "\($0).jpg", taken: 1, size: 1) }, total: count)
        },
        thumbnail: { _, _ in nil },
        fetch: { _, _, _ throws(FileTransferError) in throw .notFound }
    ), pageSize: 3)

    private nonisolated static func album(_ id: String, _ kind: PhotoAlbum.Kind, _ count: Int32) -> PhotoAlbum {
        .init(id: id, name: String(id.split(separator: "/").last!), kind: kind, count: count)
    }

    private func loaded() async throws {
        browser.connected()
        try await eventually("the albums are here") { browser.status == .loaded }
    }

    @Test func loadsAllPagesInTheOrderOfThePhone() async throws {
        #expect(browser.status == .waiting && albumRequests.isEmpty)
        try await loaded()
        #expect(browser.albums == stored)
        #expect(albumRequests == [nil, "/favorites"])
        #expect(browser.library == nil && photoRequests.isEmpty, "photos only for an open album")
    }

    @Test func anAlbumOpensWhereTheUserLeftIt() async throws {
        try await loaded()
        browser.open(stored[1])
        let camera = try #require(browser.library)
        try await eventually("its photos") { camera.photos.count == 2 }
        #expect(browser.openAlbum == stored[1] && photoRequests == ["/camera"])
        camera.scrollOffset = 70
        camera.selectAll()

        stored[1] = Self.album("/camera", .camera, 5)
        browser.closeAlbum()
        #expect(browser.openAlbum == nil && browser.library == nil && camera.selection.isEmpty)
        try await eventually("the new number") { browser.albums[1].count == 5 }

        browser.open(browser.albums[3])
        #expect(browser.library !== camera)
        browser.closeAlbum()
        browser.open(browser.albums[1])
        #expect(browser.library === camera && camera.scrollOffset == 70)
        try await eventually("the new photos") { camera.photos.count == 5 }
    }

    @Test func anAlbumThatIsGoneIsForgottenButNotWhileItIsOpen() async throws {
        try await loaded()
        browser.open(stored[3])
        let trips = try #require(browser.library)
        try await eventually("its photo") { trips.photos.count == 1 }
        stored.removeLast()
        browser.connected()
        try await eventually("gone") { browser.albums.count == 3 && trips.photos.isEmpty }
        #expect(browser.library === trips && trips.status == .loaded)

        browser.closeAlbum()
        try await eventually("asked again") { albumRequests.count == 4 }
        try await Task.sleep(for: .milliseconds(20))
        browser.open(Self.album("DCIM/Trips", .folder, 1))
        #expect(browser.library !== trips)
    }

    @Test func errorsAreShownOnlyWithoutAlbums() async throws {
        failure = .offline
        browser.connected()
        try await eventually("offline") { browser.status == .failed(.offline) }
        failure = .disconnected
        browser.connected()
        try await eventually("ended") { browser.status == .failed(.disconnected) }
        browser.connected()
        #expect(browser.status == .failed(.disconnected), "an older phone would end each session")
        failure = nil
        browser.reload()
        try await eventually("loaded") { browser.status == .loaded }

        failure = .timedOut
        browser.reload()
        try await Task.sleep(for: .milliseconds(20))
        #expect(browser.status == .loaded && browser.albums == stored)
        failure = .noAccess
        browser.reload()
        try await eventually("no longer allowed") { browser.status == .failed(.noAccess) }
        #expect(browser.albums.isEmpty)
    }

    /// A phone whose pages never end must not keep this Mac busy forever.
    @Test func aListThatNeverEndsIsCut() async throws {
        var pages = 0
        let browser = AlbumBrowser(deviceId: "phone", source: PhotoSource(
            albums: { _, _ in
                pages += 1
                return Page(items: [Self.album("a", .folder, 1)], next: "a", total: 9)
            },
            list: { _, _, _ in Page(items: [], total: 0) }, thumbnail: { _, _ in nil },
            fetch: { _, _, _ throws(FileTransferError) in throw .notFound }
        ))
        browser.connected()
        try await eventually("cut") { browser.status == .loaded }
        #expect(pages == 50 && browser.albums.count == 1)
    }
}
