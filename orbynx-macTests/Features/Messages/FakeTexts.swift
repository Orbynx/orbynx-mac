import Foundation
import OrbynxProtocol
@testable import orbynx_mac

/// The texts and contacts of a made-up phone.
final class FakeTexts {
    var conversations: [Conversation] = []
    /// By conversation, the newest first.
    var texts: [Conversation.ID: [TextMessage]] = [:]
    var contacts: [PhoneContact] = []
    /// Every list fails with it.
    var failure: FileListError?
    /// Sending to these numbers fails.
    var refused: [String: TextSendError] = [:]
    /// Lists and texts wait until this is false.
    var isSlow = false

    /// What was asked for, such as `conversations maya` or `texts 3 @2`.
    private(set) var requests: [String] = []
    private(set) var sent: [String] = []
    /// What was marked as read, such as `1 up to 12`.
    private(set) var read: [String] = []

    var source: MessageSource {
        MessageSource(
            state: { _ in nil },
            conversations: { [self] _, query, page throws(FileListError) in
                try await list("conversations \(query ?? "")", page) {
                    query.map { query in conversations.filter { $0.title.contains(query) || $0.text.text.contains(query) } } ?? conversations
                }
            },
            texts: { [self] _, id, page throws(FileListError) in try await list("texts \(id)", page) { texts[id] ?? [] } },
            contacts: { [self] _, query, page throws(FileListError) in
                try await list("contacts \(query ?? "")", page) { query.map { query in contacts.filter { $0.name.contains(query) } } ?? contacts }
            },
            markRead: { [self] _, conversation, text in read.append("\(conversation) up to \(text)") },
            send: { [self] _, text, number throws(TextSendError) in
                sent.append("\(number): \(text)")
                await pause()
                if let error = refused[number] { throw error }
                return conversations.first { $0.recipients.map(\.number) == [number] }?.id
            }
        )
    }

    private func pause() async {
        repeat { try? await Task.sleep(for: .milliseconds(2)) } while isSlow
    }

    /// The cursor is a position, which is enough here.
    private func list<Item>(_ name: String, _ page: PageRequest, _ all: () -> [Item]) async throws(FileListError) -> Page<Item> {
        requests.append(name + (page.hasCursor ? " @\(page.cursor)" : ""))
        let found = all()
        await pause()
        if let failure { throw failure }
        let start = Int(page.cursor) ?? 0
        let end = min(start + Int(page.limit), found.count)
        return Page(items: start < end ? Array(found[start..<end]) : [], next: end < found.count ? "\(end)" : nil, total: found.count)
    }

    static func text(_ id: String, _ text: String = "Hi", time: Int64 = 1_798_100_000, mine: Bool = false, state: TextMessage.State = .unspecified) -> TextMessage {
        .init(id: id, text: text, time: time, mine: mine, state: state)
    }

    static func conversation(_ id: String, _ number: String, name: String? = nil, text: TextMessage = text("1"), unread: Int32 = 0, canReply: Bool = true) -> Conversation {
        .init(id: id, recipients: [.init(number: number, name: name)], text: text, unread: unread, canReply: canReply)
    }
}
