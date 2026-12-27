import Foundation
import Observation
import OrbynxProtocol

/// A long list of the phone that can be searched, and narrowed to one kind of
/// item. The phone does both, because this Mac has only the first pages.
@Observable
final class SearchableList<Item: Equatable & Identifiable & Sendable> {
    /// Everything, without a search.
    let all: PagedList<Item>
    /// What the user is searching for.
    private(set) var query = ""
    private(set) var isNarrowed = false
    /// What was found last. `nil` while everything is shown.
    private(set) var results: PagedList<Item>?

    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private let searchDelay: Duration
    @ObservationIgnored private let fetch: Fetch

    typealias Fetch = (_ query: String?, _ isNarrowed: Bool, PageRequest) async throws(FileListError) -> Page<Item>

    init(pageSize: Int = 100, searchDelay: Duration = .milliseconds(180), fetch: @escaping Fetch) {
        (self.searchDelay, self.fetch) = (searchDelay, fetch)
        all = PagedList(pageSize: pageSize) { page throws(FileListError) in try await fetch(nil, false, page) }
    }

    /// What was found, or else everything.
    var shown: PagedList<Item> { results ?? all }

    /// Searches once the user stops typing. What was there stays until then.
    func search(_ text: String) {
        guard text != query else { return }
        query = text
        find(after: searchDelay)
    }

    func narrow(_ isNarrowed: Bool) {
        guard isNarrowed != self.isNarrowed else { return }
        self.isNarrowed = isNarrowed
        find(after: .zero)
    }

    private func find(after delay: Duration) {
        searching?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(Conversation.maxQuery)
        let wanted = trimmed.isEmpty ? nil : String(String.UnicodeScalarView(trimmed))
        guard wanted != nil || isNarrowed else {
            results?.stop()
            results = nil
            return
        }
        searching = Task { [fetch, isNarrowed] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let list = PagedList<Item> { page throws(FileListError) in try await fetch(wanted, isNarrowed, page) }
            list.reload()
            await list.finish()
            guard !Task.isCancelled else { return list.stop() }
            results?.stop()
            results = list
        }
    }

    /// Something changed on the phone.
    func reload() {
        // An answer that ended the session would do it each time.
        if all.status != .failed(.disconnected) { all.reload() }
        results?.reload()
    }

    /// Shows why there is nothing, and forgets what was there.
    func fail(_ error: FileListError) {
        searching?.cancel()
        results?.stop()
        (query, isNarrowed, results) = ("", false, nil)
        all.fail(error)
    }
}
