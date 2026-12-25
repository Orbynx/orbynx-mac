import CoreGraphics
import Foundation
import ImageIO
import OrbynxProtocol
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import orbynx_mac

/// The photos of a made-up phone.
@Suite("PhotoLibrary", .timeLimit(.minutes(1)))
final class PhotoLibraryTests {
    private var stored: [Photo] = (1...25).reversed().map { photo($0) }
    private var requests: [PageRequest] = []
    private var fetched: [String] = []
    private var thumbnailRequests = 0
    private var failure: FileListError?
    private var jpeg = picture(40, 30)
    private var content = picture(400, 300)

    /// Keeps the test alive: a request can end after it.
    private lazy var source = PhotoSource(
        albums: { _, _ throws(FileListError) in throw .notFound },
        list: { [self] _, album, page throws(FileListError) in
            #expect(album == "DCIM")
            requests.append(page)
            if let failure { throw failure }
            let start = Int64(page.cursor).flatMap { cursor in stored.firstIndex { $0.taken < cursor } } ?? 0
            let items = Array(stored[start...].prefix(Int(page.limit)))
            return Page(items: items, next: items.last == stored.last ? nil : "\(items.last!.taken)", total: stored.count)
        },
        thumbnail: { [self] _, _ in
            thumbnailRequests += 1
            return jpeg
        },
        fetch: { [self] _, path, receiver throws(FileTransferError) in
            fetched.append(path)
            try receiver.start(.init(id: 1, size: Int64(content.count), modified: 1))
            try receiver.write(content.prefix(100))
            try receiver.write(content.dropFirst(100))
        }
    )
    private lazy var pictures = PhotoPictures(deviceId: "phone", source: source)
    private lazy var library = PhotoLibrary(album: "DCIM", deviceId: "phone", source: source, pictures: pictures, pageSize: 10)

    private nonisolated static func photo(_ id: Int, size: Int64 = 5) -> Photo {
        .init(id: "\(id)", path: "DCIM/\(id).jpg", taken: Int64(id) * 86_400 * 10, size: size)
    }

    private nonisolated static func picture(_ width: Int, _ height: Int, as type: UTType = .jpeg, orientation: Int = 1) -> Data {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private var ids: [Int] { library.photos.compactMap { Int($0.id) } }

    private func loaded(_ count: Int) async throws {
        try await eventually("\(count) are loaded") { library.status == .loaded && library.photos.count == count }
    }

    @Test func loadsPageByPage() async throws {
        #expect(library.status == .waiting && requests.isEmpty)
        library.connected()
        #expect(library.status == .loading)
        try await loaded(10)
        #expect(library.total == 25 && library.hasMore)
        library.loadMore()
        library.loadMore() // Still loading.
        try await loaded(20)
        library.loadMore()
        try await loaded(25)
        #expect(ids == Array((1...25).reversed()) && !library.hasMore)
        #expect(library.months.flatMap(\.photos) == library.photos)
        #expect(requests.map(\.limit) == [10, 10, 10])
    }

    /// The end of the list asks only once for each page.
    @Test func reloadingDoesNotForgetThePageThatWasLoading() async throws {
        library.connected()
        try await loaded(10)
        library.loadMore()
        library.reload()
        try await loaded(20)
        try await Task.sleep(for: .milliseconds(20))
        #expect(library.photos.count == 20, "and not one page more")
        library.reload()
        library.reload()
        try await eventually("asked again") { requests.count >= 5 }
        try await Task.sleep(for: .milliseconds(20))
        #expect(library.photos.count == 20)
    }

    @Test func newPhotosComeWithoutLosingThePlace() async throws {
        library.connected()
        try await loaded(10)
        library.loadMore()
        try await loaded(20)
        library.toggle(library.photos[0])
        library.toggle(library.photos[1])

        library.connected()
        try await eventually("asked again") { requests.count == 3 }
        try await Task.sleep(for: .milliseconds(20))
        #expect(library.photos.count == 20 && requests.count == 3, "nothing changed")

        stored.removeFirst()
        stored.insert(Self.photo(26), at: 0)
        library.reload()
        #expect(library.status == .loaded, "the old ones stay visible")
        try await eventually("the new one is first") { ids.first == 26 }
        #expect(library.photos.count == 20)
        #expect(library.selection == ["24"], "one is gone")
    }

    @Test func errorsAreShownOnlyWithoutPhotos() async throws {
        failure = .offline
        library.connected()
        try await eventually("offline") { library.status == .failed(.offline) }
        failure = .disconnected
        library.connected()
        try await eventually("ended") { library.status == .failed(.disconnected) }
        library.connected()
        #expect(library.status == .failed(.disconnected), "it doesn't ask again by itself")
        failure = nil
        library.reload()
        try await loaded(10)

        failure = .timedOut
        library.loadMore()
        try await eventually("said") { library.couldNotLoadMore }
        library.reload()
        try await eventually("asked") { requests.count == 5 }
        #expect(library.photos.count == 10 && library.status == .loaded)
        failure = .noAccess
        library.reload()
        try await eventually("no longer allowed") { library.status == .failed(.noAccess) }
        #expect(library.photos.isEmpty)
    }

    @Test func movesToTheNextPhotoAndLoadsMoreInTime() async throws {
        library.connected()
        try await loaded(10)
        let first = library.photos[0]
        #expect(library.photo(-1, after: first) == nil)
        #expect(library.photo(1, after: first)?.id == "24")
        #expect(requests.count == 1)
        #expect(library.photo(1, after: library.photos[5])?.id == "19")
        try await loaded(20)
    }

    @Test func selectsRanges() async throws {
        library.connected()
        try await loaded(10)
        library.toggle(library.photos[2])
        library.selectRange(to: library.photos[5])
        #expect(library.selectedPhotos == Array(library.photos[2...5]))
        library.selectAll()
        #expect(library.selection.count == 10)
        library.clearSelection()
        #expect(library.selection.isEmpty)
    }

    @Test func picturesAreAskedForOnce() async throws {
        let photo = Self.photo(1)
        #expect(pictures.thumbnail(of: photo) == nil)
        #expect(await pictures.loadThumbnail(of: photo)?.width == 40)
        #expect(await pictures.loadThumbnail(of: photo) === pictures.thumbnail(of: photo))
        #expect(thumbnailRequests == 1)
        #expect(pictures.thumbnail(of: Self.photo(1, size: 6)) == nil, "it was edited")

        #expect(try await pictures.loadOriginal(of: photo).width == 400)
        #expect(pictures.original(of: photo) != nil)
        _ = try await pictures.loadOriginal(of: photo)
        #expect(fetched == ["DCIM/1.jpg"])
    }

    @Test func untrustedPicturesAreRefused() async throws {
        #expect(await PhotoDecoder.thumbnail(Self.picture(40, 30, as: .png)) == nil, "not a JPEG")
        #expect(await PhotoDecoder.thumbnail(Self.picture(1025, 3)) == nil, "too large")
        #expect(await PhotoDecoder.thumbnail(Data("no picture".utf8)) == nil)
        content = Data(repeating: 1, count: 500)
        await #expect(throws: FileTransferError.self) { try await pictures.loadOriginal(of: Self.photo(1)) }
        #expect(throws: FileTransferError.self) { try PhotoBuffer().start(.init(id: 1, size: PhotoBuffer.maxBytes + 1, modified: 1)) }
    }

    @Test func aPhotoIsTheRightWayUpAndNotTooLarge() async throws {
        let turned = try #require(await PhotoDecoder.original(Self.picture(400, 300, orientation: 6)))
        #expect(turned.width == 300 && turned.height == 400)
        #expect(await PhotoDecoder.original(Self.picture(8000, 10))?.width == PhotoDecoder.maxSize)
        #expect(await PhotoDecoder.original(Self.picture(40, 30, as: .heic))?.width == 40)
    }

    @Test func groupsByMonth() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func photo(_ date: String) -> Photo {
            .init(id: date, path: "a", taken: Int64(try! Date(date, strategy: .iso8601).timeIntervalSince1970), size: 1)
        }
        let photos = ["2026-12-31T23:59:59Z", "2026-12-01T00:00:00Z", "2026-11-30T23:59:59Z", "2025-11-02T00:00:00Z"].map(photo)
        let months = PhotoMonth.group(photos, calendar: calendar)
        #expect(months.map(\.id) == ["2026-12", "2026-11", "2025-11"])
        #expect(months.map(\.photos.count) == [2, 1, 1])
        #expect(PhotoMonth.group([]).isEmpty)
    }
}
