import OrbynxProtocol

/// What waits to be sent in one session, in this order.
nonisolated struct Outbox: Sendable {
    struct Item: Sendable {
        let message: PeerMessage.Content
        /// Called once the message has left.
        let onSent: (@Sendable () -> Void)?
    }

    let items: AsyncStream<Item>
    private let continuation: AsyncStream<Item>.Continuation

    init() { (items, continuation) = AsyncStream.makeStream() }

    func yield(_ message: PeerMessage.Content, onSent: (@Sendable () -> Void)? = nil) {
        continuation.yield(Item(message: message, onSent: onSent))
    }

    /// Nothing after this is sent.
    func finish() { continuation.finish() }
}
