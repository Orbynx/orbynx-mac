import CoreGraphics
import Foundation
import Observation

/// What the photos need from the connected phones.
struct PhotoSource {
    var list: (_ deviceId: String, PageRequest) async throws(FileListError) -> Page<Photo>
    /// A JPEG, or `nil` if there is none.
    var thumbnail: (_ deviceId: String, _ photoId: String) async -> Data?
    /// The whole file, ahead of other downloads.
    var fetch: (_ deviceId: String, _ path: String, any FileReceiver) async throws(FileTransferError) -> Void
}

/// The photos of one phone, the newest first, and which are selected. Lists,
/// thumbnails and photos stay in memory only.
@Observable
final class PhotoLibrary {
    enum Status: Equatable {
        /// Not asked for yet, because the phone was not connected.
        case waiting
        case loading
        case loaded
        case failed(FileListError)
    }

    private(set) var status = Status.waiting
    /// Everything loaded so far.
    private(set) var photos: [Photo] = []
    /// The same photos by month.
    private(set) var months: [PhotoMonth] = []
    /// How many the phone has.
    private(set) var total = 0
    /// Where the next page starts. `nil` if everything is loaded.
    private(set) var next: String?
    /// The last attempt to load more failed.
    private(set) var couldNotLoadMore = false
    private(set) var selection: Set<Photo.ID> = []

    /// Where the page opens. Not observed: scrolling must not draw it again.
    @ObservationIgnored var scrollOffset = 0.0
    /// Where a range starts.
    @ObservationIgnored private var anchor: Photo.ID?
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// `loading` is the next page, not a reload.
    @ObservationIgnored private var isLoadingMore = false
    /// The next page is needed after the reload that is running.
    @ObservationIgnored private var wantsMore = false
    /// By photo, not by its id: an edited one keeps the id. They empty
    /// themselves when macOS needs the memory.
    @ObservationIgnored private let thumbnails = PhotoCache(megabytes: 200)
    @ObservationIgnored private let originals = PhotoCache(megabytes: 300)

    @ObservationIgnored private let deviceId: String
    @ObservationIgnored private let source: PhotoSource
    @ObservationIgnored private let pageSize: Int

    init(deviceId: String, source: PhotoSource, pageSize: Int = PageRequest.maxLimit) {
        (self.deviceId, self.source, self.pageSize) = (deviceId, source, pageSize)
    }

    var hasMore: Bool { next != nil }

    // MARK: - Loading

    /// The phone connected, or the page opened. Loads the photos, or looks for new ones.
    ///
    /// Not after `disconnected`: a phone app that doesn't know photos ends the
    /// session when it is asked, and asking again each time would never stop.
    func connected() {
        if [.waiting, .loaded, .failed(.offline)].contains(status) { reload() }
    }

    /// Loads them again from the start. What is there already stays visible.
    func reload() {
        // The end of the list asks only once for each page, so this must not forget it.
        if isLoadingMore { (isLoadingMore, wantsMore) = (false, true) }
        loading?.cancel()
        if status != .loaded { status = .loading }
        loading = Task {
            var result = await page(after: nil)
            // Changed, so the later pages are needed again too. Otherwise the
            // list would get shorter than where the user is in it.
            if case .success(var all) = result, !isUnchanged(in: all) {
                while !Task.isCancelled, all.items.count < photos.count, let next = all.next,
                      case .success(let more) = await page(after: next) {
                    all = Page(items: all.items + more.items, next: more.next, total: more.total)
                }
                result = .success(all)
            }
            guard !Task.isCancelled else { return }
            loading = nil
            switch result {
            case .success(let all) where isUnchanged(in: all): break
            case .success(let all): show(all)
            case .failure(let error) where status == .loaded && error != .noAccess: break // The last known ones.
            case .failure(let error):
                show(Page(items: [], total: 0))
                status = .failed(error)
            }
            if wantsMore {
                wantsMore = false
                loadMore()
            }
        }
    }

    /// Loads the next page, after what is being loaded already.
    func loadMore() {
        guard status == .loaded, let next else { return }
        guard loading == nil else {
            if !isLoadingMore { wantsMore = true }
            return
        }
        couldNotLoadMore = false
        isLoadingMore = true
        loading = Task {
            let result = await page(after: next)
            guard !Task.isCancelled else { return }
            (loading, isLoadingMore) = (nil, false)
            switch result {
            case .success(let page): show(Page(items: photos + page.items, next: page.next, total: page.total))
            case .failure: couldNotLoadMore = true
            }
        }
    }

    /// As far as the first page tells.
    private func isUnchanged(in firstPage: Page<Photo>) -> Bool {
        status == .loaded && total == firstPage.total && photos.starts(with: firstPage.items)
    }

    private func show(_ page: Page<Photo>) {
        // One can come twice if its date changed between two pages.
        var seen: Set<Photo.ID> = []
        photos = page.items.filter { seen.insert($0.id).inserted }
        months = PhotoMonth.group(photos)
        (total, next, couldNotLoadMore, status) = (page.total, page.next, false, .loaded)
        selection.formIntersection(seen)
    }

    private func page(after cursor: String?) async -> Result<Page<Photo>, FileListError> {
        do {
            return .success(try await source.list(deviceId, PageRequest(limit: pageSize, cursor: cursor)))
        } catch {
            return .failure(error)
        }
    }

    // MARK: - Pictures

    /// The thumbnail, if it is here already.
    func thumbnail(of photo: Photo) -> CGImage? { thumbnails[photo] }

    /// `nil` if there is none, or if the task was cancelled.
    func loadThumbnail(of photo: Photo) async -> CGImage? {
        if let known = thumbnails[photo] { return known }
        guard let jpeg = await source.thumbnail(deviceId, photo.id), let image = await PhotoDecoder.thumbnail(jpeg) else { return nil }
        thumbnails[photo] = image
        return image
    }

    /// The whole photo, if it is here already.
    func original(of photo: Photo) -> CGImage? { originals[photo] }

    /// Gets the whole photo, to look at it. Cancel the task to stop the phone too.
    func loadOriginal(of photo: Photo) async throws(FileTransferError) -> CGImage {
        if let known = originals[photo] { return known }
        let buffer = PhotoBuffer()
        try await source.fetch(deviceId, photo.path, buffer)
        guard let image = await PhotoDecoder.original(buffer.data) else {
            throw .notSaved("This Mac can't show this photo. You can still download it.")
        }
        originals[photo] = image
        return image
    }

    // MARK: - Moving and selecting

    /// The photo that is `distance` further in the list. Loads more before the end comes.
    func photo(_ distance: Int, after photo: Photo) -> Photo? {
        guard let index = photos.firstIndex(where: { $0.id == photo.id }) else { return nil }
        let target = index + distance
        if target + 5 >= photos.count { loadMore() }
        return photos.indices.contains(target) ? photos[target] : nil
    }

    /// In the order of the list.
    var selectedPhotos: [Photo] { photos.filter { selection.contains($0.id) } }

    func toggle(_ photo: Photo) {
        if selection.remove(photo.id) == nil { selection.insert(photo.id) }
        anchor = photo.id
    }

    /// Adds everything from the last toggled photo to this one.
    func selectRange(to photo: Photo) {
        guard let end = photos.firstIndex(where: { $0.id == photo.id }) else { return }
        guard let start = photos.firstIndex(where: { $0.id == anchor }) else { return toggle(photo) }
        selection.formUnion(photos[min(start, end)...max(start, end)].map(\.id))
    }

    /// Everything that is loaded. The next pages are not.
    func selectAll() { selection = Set(photos.map(\.id)) }

    func clearSelection() {
        selection = []
        anchor = nil
    }
}

/// Decoded pictures by photo.
private final class PhotoCache {
    private final class Key: NSObject {
        let photo: Photo
        init(_ photo: Photo) { self.photo = photo }
        override var hash: Int { photo.hashValue }
        override func isEqual(_ other: Any?) -> Bool { (other as? Key)?.photo == photo }
    }

    private let images = NSCache<Key, CGImage>()

    init(megabytes: Int) { images.totalCostLimit = megabytes << 20 }

    subscript(photo: Photo) -> CGImage? {
        get { images.object(forKey: Key(photo)) }
        set {
            guard let newValue else { return images.removeObject(forKey: Key(photo)) }
            images.setObject(newValue, forKey: Key(photo), cost: newValue.bytesPerRow * newValue.height)
        }
    }
}
