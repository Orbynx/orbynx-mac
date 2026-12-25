import Foundation
import Observation
import OrbynxProtocol

/// The conversations of one phone, the search in them, and which one is open.
/// Everything stays in memory only.
@Observable
final class MessageBrowser {
    /// The newest first.
    let conversations: PagedList<Conversation>
    /// What the user is searching for. Empty for all conversations.
    private(set) var query = ""
    /// What was found for the last `query`. `nil` without a search.
    private(set) var results: PagedList<Conversation>?
    /// The conversation that the user is in.
    private(set) var thread: ConversationThread?
    /// Whether the phone can be asked.
    private(set) var isReady = false

    /// The newest text that the user has seen in each conversation. Hides the
    /// number of unread ones until the phone knows it, which then remembers it.
    private var seen: [Conversation.ID: TextMessage.ID] = [:]
    /// Up to where the phone was told, in this session.
    @ObservationIgnored private var told: [Conversation.ID: TextMessage.ID] = [:]
    /// Whether the user can see the page: a text that arrives while they are
    /// in another app is not read.
    @ObservationIgnored private var isVisible = false
    /// Those that were open before, with their drafts.
    @ObservationIgnored private var threads: [Conversation.ID: ConversationThread] = [:]
    /// A text was sent to this number, and its conversation is not listed yet.
    @ObservationIgnored private var expected: (id: Conversation.ID?, number: String, since: Date)?
    @ObservationIgnored private var searching: Task<Void, Never>?

    @ObservationIgnored private let deviceId: String
    @ObservationIgnored private let source: MessageSource
    @ObservationIgnored private let searchDelay: Duration

    init(deviceId: String, source: MessageSource, pageSize: Int = 100, searchDelay: Duration = .milliseconds(180)) {
        (self.deviceId, self.source, self.searchDelay) = (deviceId, source, searchDelay)
        conversations = PagedList(pageSize: pageSize) { page throws(FileListError) in try await source.conversations(deviceId, nil, page) }
        conversations.onLoad = { [weak self] in self?.conversationsLoaded() }
    }

    /// The page opened, or something changed on the phone.
    ///
    /// - Parameter state: `nil` if the phone is not connected. The last known
    ///   texts stay then.
    func update(_ state: DeviceConnections.TextsState?) {
        isReady = state?.access ?? false
        // It may not have got the last ones.
        if !isReady { told = [:] }
        guard let state else { return }
        guard state.access else {
            endSearch()
            conversations.fail(.noAccess)
            (thread, threads, expected) = (nil, [:], nil)
            return
        }
        // An answer that ended the session would do it each time.
        if conversations.status != .failed(.disconnected) { conversations.reload() }
        results?.reload()
        thread?.texts.reload()
    }

    func setVisible(_ isVisible: Bool) {
        self.isVisible = isVisible
        markSeen()
    }

    // MARK: - Search

    /// Looks for names, numbers and texts, once the user stops typing. The last
    /// results stay until the new ones are here.
    func search(_ text: String) {
        query = text
        searching?.cancel()
        let wanted = String(String.UnicodeScalarView(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(Conversation.maxQuery)))
        guard !wanted.isEmpty else { return endSearch() }
        searching = Task {
            try? await Task.sleep(for: searchDelay)
            guard !Task.isCancelled else { return }
            let list = PagedList { [source, deviceId] page throws(FileListError) in try await source.conversations(deviceId, wanted, page) }
            list.reload()
            await list.finish()
            guard !Task.isCancelled else { return list.stop() }
            results?.stop()
            results = list
        }
    }

    func endSearch() {
        searching?.cancel()
        results?.stop()
        (query, results) = ("", nil)
    }

    // MARK: - Conversations

    /// How many texts to show as new.
    func unread(in conversation: Conversation) -> Int {
        seen[conversation.id] == newestText(of: conversation) ? 0 : Int(conversation.unread)
    }

    /// In a search, `conversation.text` is the one that was found.
    private func newestText(of conversation: Conversation) -> TextMessage.ID {
        (conversations.items.first { $0.id == conversation.id } ?? conversation).text.id
    }

    /// - Parameter conversation: from the list, or from the results. Then it
    ///   opens at the text that was found.
    func open(_ conversation: Conversation) {
        expected = nil
        let thread = threads[conversation.id] ?? ConversationThread(conversation, deviceId: deviceId, source: source)
        thread.onLoad = { [weak self] in self?.markSeen() }
        threads[conversation.id] = thread
        self.thread = thread
        if isReady { thread.texts.reload() }
        if results != nil, MessageText.contains(conversation.text.text, query) { thread.reveal(conversation.text.id) }
        markSeen()
    }

    func close() { thread = nil }

    /// A new text was sent. Opens its conversation, which may have to appear first.
    func sent(to number: String, in id: Conversation.ID?) {
        endSearch()
        expected = (id, number, .now)
        openExpected()
    }

    private func openExpected() {
        // Much later, the user is doing something else.
        guard let expected, expected.since.timeIntervalSinceNow > -30 else { return }
        let conversation = conversations.items.first { conversation in
            if let id = expected.id { return conversation.id == id }
            return conversation.recipients.count == 1 && SendTextRequest.number(from: conversation.recipients[0].number) == expected.number
        }
        if let conversation { open(conversation) }
    }

    private func conversationsLoaded() {
        for conversation in conversations.items { threads[conversation.id]?.conversation = conversation }
        openExpected()
        markSeen()
    }

    private func markSeen() {
        guard isVisible, let thread else { return }
        let conversation = thread.conversation
        let newest = newestText(of: conversation)
        if seen[conversation.id] != newest { seen[conversation.id] = newest }
        // Only what is really on the screen, and not again after each change.
        guard isReady, conversation.unread > 0, thread.texts.status == .loaded, let shown = thread.texts.items.first?.id,
              told[conversation.id] != shown else { return }
        told[conversation.id] = shown
        source.markRead(deviceId, conversation.id, shown)
    }
}
