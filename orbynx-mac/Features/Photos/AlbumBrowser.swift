import Foundation
import Observation
import OrbynxProtocol

/// The albums of one phone, and which one the user is in. Everything stays in
/// memory only.
@Observable
final class AlbumBrowser {
    private(set) var status = PhotoLibrary.Status.waiting
    /// In the order of the phone.
    private(set) var albums: [PhotoAlbum] = []
    /// `nil` while the user looks at the list of albums.
    private(set) var openAlbum: PhotoAlbum?
    /// The photos of `openAlbum`.
    private(set) var library: PhotoLibrary?

    /// Where the list of albums opens. Not observed: scrolling must not draw it again.
    @ObservationIgnored var scrollOffset = 0.0
    @ObservationIgnored let pictures: PhotoPictures
    /// Those that were open before, so that they open where the user left them.
    @ObservationIgnored private var libraries: [PhotoAlbum.ID: PhotoLibrary] = [:]
    @ObservationIgnored private var loading: Task<Void, Never>?

    @ObservationIgnored private let deviceId: String
    @ObservationIgnored private let source: PhotoSource
    @ObservationIgnored private let pageSize: Int

    /// A phone has far fewer. It ends a list that would go on forever.
    private static let maxPages = 50

    init(deviceId: String, source: PhotoSource, pageSize: Int = PageRequest.maxLimit) {
        (self.deviceId, self.source, self.pageSize) = (deviceId, source, pageSize)
        pictures = PhotoPictures(deviceId: deviceId, source: source)
    }

    /// The phone connected, or the page opened. Loads the albums and the open
    /// one, or looks for changes. Not after `disconnected`, for the same reason
    /// as `PhotoLibrary.connected`.
    func connected() {
        if [.waiting, .loaded, .failed(.offline)].contains(status) { reload() }
        library?.connected()
    }

    /// Loads the list of albums again. What is there already stays visible.
    func reload() {
        loading?.cancel()
        if status != .loaded { status = .loading }
        loading = Task {
            do throws(FileListError) {
                let all = try await allAlbums()
                guard !Task.isCancelled else { return }
                show(all)
                status = .loaded
            } catch {
                // Otherwise the last known ones stay.
                guard !Task.isCancelled, status != .loaded || error == .noAccess else { return }
                show([])
                status = .failed(error)
            }
        }
    }

    private func allAlbums() async throws(FileListError) -> [PhotoAlbum] {
        var all: [PhotoAlbum] = []
        var cursor: String?
        for _ in 0..<Self.maxPages {
            let page = try await source.albums(deviceId, PageRequest(limit: pageSize, cursor: cursor))
            all += page.items
            cursor = page.next
            if cursor == nil { break }
        }
        // One can come twice if albums change between two pages.
        var seen: Set<PhotoAlbum.ID> = []
        return all.filter { seen.insert($0.id).inserted }
    }

    private func show(_ all: [PhotoAlbum]) {
        if albums != all { albums = all }
        // The open one stays, also if its last photo is gone: it says so.
        let known = Set(all.map(\.id) + [openAlbum?.id].compactMap(\.self))
        libraries = libraries.filter { known.contains($0.key) }
    }

    func open(_ album: PhotoAlbum) {
        let library = libraries[album.id]
            ?? PhotoLibrary(album: album.id, deviceId: deviceId, source: source, pictures: pictures, pageSize: pageSize)
        libraries[album.id] = library
        (openAlbum, self.library) = (album, library)
        library.connected()
    }

    /// Back to the list of albums, whose numbers may have changed.
    func closeAlbum() {
        library?.clearSelection()
        (openAlbum, library) = (nil, nil)
        connected()
    }
}
