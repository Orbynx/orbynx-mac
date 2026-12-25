import Foundation
import Observation
import OrbynxProtocol

/// Walks through the folders of one phone, a page at a time, and remembers
/// what is selected. Keeps the folder being shown and those above it, in memory.
@Observable
final class FileBrowser {
    /// What the page shows of one folder. A value, so that a folder that is
    /// fading out doesn't show the next one's files.
    struct Listing: Equatable {
        enum Status: Equatable {
            /// Not asked for yet, because the phone was not connected.
            case waiting
            case loading
            case loaded
            case failed(FileListError)
        }

        /// The names of the folders on the way. Empty at the top.
        var path: [String] = []
        var status = Status.waiting
        /// Everything loaded so far, in the phone's order.
        var entries: [FileEntry] = []
        /// How many the folder has.
        var total = 0
        /// Where the next page starts. `nil` if everything is loaded.
        var next: String?
        /// The last attempt to load more failed.
        var couldNotLoadMore = false

        var hasMore: Bool { next != nil }

        /// As far as the first page tells.
        func isUnchanged(in firstPage: Page<FileEntry>) -> Bool {
            total == firstPage.total && entries.starts(with: firstPage.items)
        }
    }

    typealias List = (_ path: String, PageRequest) async throws(FileListError) -> Page<FileEntry>

    /// The folder the user is in, or on the way to: `listing` follows once its
    /// files are here, so that a page never slides in empty.
    private(set) var path: [String] = []
    private(set) var listing = Listing()
    private(set) var selection: Set<FileEntry.ID> = []
    /// Loading the same folder again, while its files stay visible.
    private(set) var isReloading = false
    /// Whether the last step went into a folder, for the animation.
    private(set) var wentDeeper = true

    /// Where a range starts.
    @ObservationIgnored private var anchor: FileEntry.ID?
    /// The page being loaded. Cancelled when the user moves on.
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Shows that a folder is loading, if its files take long.
    @ObservationIgnored private var patience: Task<Void, Never>?
    /// `loadMore` came while something else was loading.
    @ObservationIgnored private var wantsMore = false
    /// The folders above the current one as they were left, for going back.
    @ObservationIgnored private var visited: [[String]: Listing] = [:]
    /// How far the current folder and those above it are scrolled down. Not
    /// observed: scrolling must not draw the page again.
    @ObservationIgnored private var scrollOffsets: [[String]: Double] = [:]
    @ObservationIgnored private let patienceTime: Duration
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private let list: List

    /// - Parameter patienceTime: how long the last folder stays while the next one loads.
    init(pageSize: Int = 100, patienceTime: Duration = .milliseconds(350), list: @escaping List) {
        self.pageSize = pageSize
        self.patienceTime = patienceTime
        self.list = list
    }

    // MARK: - Moving

    func open(_ folder: FileEntry) {
        guard folder.isFolder else { return }
        go(to: listing.path + [folder.name], deeper: true)
    }

    /// Goes back to the folder that is `depth` steps below the top. Shows it as
    /// it was at once, and then what changed on the phone.
    func goBack(to depth: Int) {
        guard (0..<path.count).contains(depth) else { return }
        go(to: Array(path.prefix(depth)), deeper: false)
    }

    /// The phone connected. Loads what could not be loaded without it.
    ///
    /// Not after `disconnected`: a phone app that doesn't know files ends the
    /// session when it is asked, and asking again each time would never stop.
    func connected() {
        guard listing.status == .waiting || listing.status == .failed(.offline) else { return }
        go(to: path, deeper: true)
    }

    /// Loads the folder again from the start.
    func reload() {
        guard listing.status == .loaded, listing.path == path else { return go(to: path, deeper: true) }
        isReloading = true
        load()
    }

    private func go(to newPath: [String], deeper: Bool) {
        if listing.status == .loaded { visited[listing.path] = listing }
        path = newPath
        wentDeeper = deeper
        isReloading = false
        wantsMore = false
        clearSelection()
        patience?.cancel()

        let known = visited.removeValue(forKey: newPath)
        visited = visited.filter { newPath.starts(with: $0.key) }
        scrollOffsets = scrollOffsets.filter { newPath.starts(with: $0.key) && (known != nil || $0.key != newPath) }
        if let known {
            listing = known
        } else if listing.status == .loaded {
            patience = Task {
                try? await Task.sleep(for: patienceTime)
                guard !Task.isCancelled else { return }
                listing = Listing(path: newPath, status: .loading)
            }
        } else {
            listing = Listing(path: newPath, status: .loading)
        }
        load(updating: known)
    }

    // MARK: - Scrolling

    /// Where the page of a folder starts: where the user left it.
    func scrollOffset(of path: [String]) -> Double { scrollOffsets[path] ?? 0 }

    /// Ignores a page that is on its way out.
    func scrolled(to offset: Double, in path: [String]) {
        if path == listing.path { scrollOffsets[path] = offset }
    }

    // MARK: - Loading

    /// Loads the first page of the current folder.
    /// - Parameter known: what is shown already, from the last visit.
    private func load(updating known: Listing? = nil) {
        loading?.cancel()
        loading = Task { [path] in
            var result = await page(of: path, after: nil)
            // Changed, so the later pages are needed again too. Otherwise the
            // folder would get shorter than where the user is in it.
            if let known, case .success(var all) = result, !known.isUnchanged(in: all) {
                while !Task.isCancelled, all.items.count < known.entries.count, let next = all.next,
                      case .success(let more) = await page(of: path, after: next) {
                    all = Page(items: all.items + more.items, next: more.next, total: more.total)
                }
                result = .success(all)
            }
            guard !Task.isCancelled else { return }
            loading = nil
            patience?.cancel()
            isReloading = false
            switch result {
            case .success(let page):
                // Unchanged, so the pages after this one can stay.
                if let known, known.isUnchanged(in: page) { break }
                listing = Listing(path: path, status: .loaded, entries: unique(page.items), total: page.total, next: page.next)
                selection.formIntersection(listing.entries.map(\.id))
            case .failure(.offline) where known != nil, .failure(.disconnected) where known != nil:
                break // The page says that this is the last known state.
            case .failure(let error):
                clearSelection()
                listing = Listing(path: path, status: .failed(error))
            }
            if wantsMore { loadMore() }
        }
    }

    /// Loads the next page, after what is being loaded already.
    func loadMore() {
        guard listing.path == path, let next = listing.next else { return }
        guard loading == nil else { return wantsMore = true }
        wantsMore = false
        listing.couldNotLoadMore = false
        loading = Task {
            let result = await page(of: listing.path, after: next)
            guard !Task.isCancelled else { return }
            loading = nil
            switch result {
            case .success(let page):
                listing.entries = unique(listing.entries + page.items)
                listing.total = page.total
                listing.next = page.next
            case .failure:
                listing.couldNotLoadMore = true
            }
        }
    }

    private func page(of path: [String], after cursor: String?) async -> Result<Page<FileEntry>, FileListError> {
        do {
            return .success(try await list(path.joined(separator: "/"), PageRequest(limit: pageSize, cursor: cursor)))
        } catch {
            return .failure(error)
        }
    }

    /// An entry can come twice if it changed on the phone between two pages.
    private func unique(_ entries: [FileEntry]) -> [FileEntry] {
        var seen: Set<FileEntry.ID> = []
        return entries.filter { seen.insert($0.id).inserted }
    }

    // MARK: - Selecting

    /// In the order of the folder.
    var selectedEntries: [FileEntry] { listing.entries.filter { selection.contains($0.id) } }

    var isEverythingSelected: Bool { !listing.entries.isEmpty && selection.count == listing.entries.count }

    func toggle(_ entry: FileEntry) {
        if selection.remove(entry.id) == nil { selection.insert(entry.id) }
        anchor = entry.id
    }

    /// Adds everything from the last toggled entry to this one.
    func selectRange(to entry: FileEntry) {
        guard let end = listing.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        guard let start = listing.entries.firstIndex(where: { $0.id == anchor }) else { return toggle(entry) }
        selection.formUnion(listing.entries[min(start, end)...max(start, end)].map(\.id))
    }

    /// Everything that is loaded. The next pages are not.
    func selectAll() { selection = Set(listing.entries.map(\.id)) }

    func clearSelection() {
        selection = []
        anchor = nil
    }
}
