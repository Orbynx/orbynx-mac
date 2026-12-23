/// Which part of a long list to send. Shared contract with Android.
nonisolated struct PageRequest: Codable, Equatable, Sendable {
    static let maxLimit = 200

    /// The most items to send, 1 to `maxLimit`. A page can have fewer and
    /// still not be the last.
    let limit: Int
    /// `Page.next` of the page before, unchanged. `nil` for the first page.
    let cursor: String?

    init(limit: Int = 100, cursor: String? = nil) {
        (self.limit, self.cursor) = (limit, cursor)
    }
}

/// One part of a long list. Shared contract with Android.
nonisolated struct Page<Item: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    let items: [Item]
    /// Where the next page starts. Only the phone knows what it means. `nil`
    /// on the last page.
    let next: String?
    /// How many items all pages have together, when this one was made.
    let total: Int

    init(items: [Item], next: String? = nil, total: Int) {
        (self.items, self.next, self.total) = (items, next, total)
    }

    /// Whether the numbers make sense. The items have rules of their own.
    var isValid: Bool {
        // An empty page with a next one could go on forever.
        items.count <= PageRequest.maxLimit && total >= items.count && (next == nil || !items.isEmpty)
    }
}
