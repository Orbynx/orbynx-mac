import OrbynxProtocol

nonisolated extension PageRequest {
    static let maxLimit = 200

    /// - Parameters:
    ///   - limit: 1 to `maxLimit`. A page can have fewer and still not be the last.
    ///   - cursor: `Page.next` of the page before, unchanged. `nil` for the first page.
    init(limit: Int = 100, cursor: String? = nil) {
        self.init()
        self.limit = Int32(limit)
        if let cursor { self.cursor = cursor }
    }
}

/// One part of a long list. Every message with a list has these three fields,
/// and this is what they have in common.
nonisolated struct Page<Item: Equatable & Sendable>: Equatable, Sendable {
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
