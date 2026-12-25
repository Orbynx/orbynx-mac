import Foundation
import Observation
import OrbynxProtocol

/// A long list of the phone, loaded one page at a time. It stays in memory only.
@Observable
final class PagedList<Item: Equatable & Identifiable & Sendable> {
    enum Status: Equatable {
        /// Not asked for yet.
        case waiting
        case loading
        case loaded
        case failed(FileListError)
    }

    private(set) var status = Status.waiting
    /// Everything loaded so far, in the order of the phone.
    private(set) var items: [Item] = []
    /// Where the next page starts. `nil` if everything is loaded.
    private(set) var next: String?
    private(set) var isLoadingMore = false
    /// The last attempt to load more failed.
    private(set) var couldNotLoadMore = false

    /// Called after `items` were loaded, also if they are the same.
    @ObservationIgnored var onLoad: () -> Void = {}
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var isReloading = false
    /// Something changed while it was loading, so what comes may be old already.
    @ObservationIgnored private var needsReload = false
    /// The end of the list asks for each page only once, so this must not
    /// forget it while it reloads.
    @ObservationIgnored private var wantsMore = false
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private let fetch: (PageRequest) async throws(FileListError) -> Page<Item>

    init(pageSize: Int = 100, fetch: @escaping (PageRequest) async throws(FileListError) -> Page<Item>) {
        (self.pageSize, self.fetch) = (pageSize, fetch)
    }

    var hasMore: Bool { next != nil }

    /// Loads it again from the start, as far as it was loaded. What is there
    /// already stays visible.
    func reload() {
        guard !isReloading else { return needsReload = true }
        loading?.cancel()
        if isLoadingMore { wantsMore = true }
        (isReloading, isLoadingMore, needsReload) = (true, false, false)
        if status != .loaded { status = .loading }
        loading = Task {
            do throws(FileListError) {
                var (all, cursor) = ([Item](), String?.none)
                repeat {
                    let page = try await fetch(PageRequest(limit: pageSize, cursor: cursor))
                    guard !Task.isCancelled else { return }
                    all += page.items
                    cursor = page.next
                } while cursor != nil && all.count < items.count
                isReloading = false
                show(all, next: cursor)
            } catch {
                guard !Task.isCancelled else { return }
                isReloading = false
                // Otherwise the last known ones stay.
                if status != .loaded || error == .noAccess {
                    let hasChanged = needsReload
                    fail(error)
                    needsReload = hasChanged
                }
            }
            if needsReload {
                reload()
            } else if wantsMore {
                wantsMore = false
                loadMore()
            }
        }
    }

    func loadMore() {
        guard status == .loaded, let next, !isLoadingMore else { return }
        guard !isReloading else { return wantsMore = true }
        (isLoadingMore, couldNotLoadMore) = (true, false)
        loading = Task {
            do throws(FileListError) {
                let page = try await fetch(PageRequest(limit: pageSize, cursor: next))
                guard !Task.isCancelled else { return }
                show(items + page.items, next: page.next)
            } catch {
                guard !Task.isCancelled else { return }
                (isLoadingMore, couldNotLoadMore) = (false, true)
            }
        }
    }

    /// Loads more until the item is there. It gives up after `maxPages`.
    func load(until id: Item.ID, maxPages: Int = 20) async -> Bool {
        for _ in 0..<maxPages {
            await finish()
            if items.contains(where: { $0.id == id }) { return true }
            guard !Task.isCancelled, status == .loaded, hasMore, !couldNotLoadMore else { return false }
            loadMore()
        }
        await finish()
        return items.contains { $0.id == id }
    }

    /// Waits for what is being loaded.
    func finish() async {
        while let current = loading, isReloading || isLoadingMore {
            await current.value
            if current.isCancelled, loading == current { return }
        }
    }

    /// Shows why there is nothing, and forgets what was there.
    func fail(_ error: FileListError) {
        stop()
        (items, next, couldNotLoadMore, status) = ([], nil, false, .failed(error))
    }

    /// Nobody needs it any more.
    func stop() {
        loading?.cancel()
        (isReloading, isLoadingMore, needsReload, wantsMore) = (false, false, false, false)
    }

    private func show(_ all: [Item], next: String?) {
        // One can come twice if it moved between two pages.
        var seen: Set<Item.ID> = []
        let new = all.filter { seen.insert($0.id).inserted }
        if new != items { items = new }
        (self.next, isLoadingMore, couldNotLoadMore, status) = (next, false, false, .loaded)
        onLoad()
    }
}
