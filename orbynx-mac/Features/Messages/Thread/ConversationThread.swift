import Foundation
import Observation
import OrbynxProtocol

/// A text that was written on this Mac, until the phone lists it.
struct OutgoingText: Equatable, Identifiable {
    enum State: Equatable {
        case sending
        case sent
        case failed(TextSendError)
    }

    let id = UUID()
    let text: String
    let date: Date
    var state = State.sending
    /// The texts that were there before: none of them is this one.
    fileprivate var older: Set<TextMessage.ID>
    /// The one that it became on the phone.
    fileprivate var landed: TextMessage.ID?

    init(text: String, date: Date, older: Set<TextMessage.ID>) {
        (self.text, self.date, self.older) = (text, date, older)
    }
}

/// The texts of one conversation, what the user writes in it, and what is on
/// its way.
@Observable
final class ConversationThread: Identifiable {
    var conversation: Conversation
    /// The newest first.
    let texts: PagedList<TextMessage>
    var draft = ""
    /// What the page shows, the oldest first.
    private(set) var rows: [ThreadRow] = []
    /// The text to scroll to and to point out. Each time a new value.
    private(set) var revealed: Reveal?

    struct Reveal: Equatable {
        let row: ThreadRow.ID
        private let id = UUID()
        fileprivate init(row: ThreadRow.ID) { self.row = row }
    }

    /// Called after `texts` were loaded.
    @ObservationIgnored var onLoad: () -> Void = {}
    @ObservationIgnored private var outgoing: [OutgoingText] = []
    /// A text keeps the row it had while it was sent, so that it doesn't jump.
    @ObservationIgnored private var rowIds: [TextMessage.ID: ThreadRow.ID] = [:]
    @ObservationIgnored private var reasons: [TextMessage.ID: TextSendError] = [:]
    /// Ends when the last text was sent.
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var revealing: Task<Void, Never>?
    @ObservationIgnored private let transmit: (_ text: String, _ number: String) async throws(TextSendError) -> Conversation.ID?

    init(_ conversation: Conversation, deviceId: String, source: MessageSource, pageSize: Int = 100) {
        self.conversation = conversation
        let id = conversation.id
        texts = PagedList(pageSize: pageSize) { page throws(FileListError) in try await source.texts(deviceId, id, page) }
        transmit = { text, number throws(TextSendError) in try await source.send(deviceId, text, number) }
        texts.onLoad = { [weak self] in
            self?.settle()
            self?.onLoad()
        }
    }

    /// `nil` if nobody can answer it, such as a bank, or several people at once.
    var number: String? { conversation.canReply ? conversation.recipients.first.flatMap { SendTextRequest.number(from: $0.number) } : nil }

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// How many characters the draft has too many.
    var excess: Int { max(0, trimmedDraft.unicodeScalars.count - SendTextRequest.maxLength) }

    /// Not before the texts are here: they tell which one is new later.
    var canSend: Bool { number != nil && texts.status == .loaded && !trimmedDraft.isEmpty && excess == 0 }

    /// Sends the draft, after those that are being sent already.
    func send() {
        guard canSend else { return }
        let text = trimmedDraft
        draft = ""
        deliver(text)
    }

    /// Sends a text again that failed.
    func sendAgain(_ row: ThreadRow.ID) {
        guard number != nil, let failed = rows.first(where: { $0.id == row }), case .bubble(let bubble) = failed.content else { return }
        discard(row)
        deliver(bubble.text)
    }

    /// Takes a failed text away that only this Mac has.
    func discard(_ row: ThreadRow.ID) {
        outgoing.removeAll { $0.id.uuidString == row && $0.landed == nil && $0.state != .sending }
        makeRows()
    }

    /// Scrolls to a text, which can be far back.
    func reveal(_ id: TextMessage.ID) {
        revealing?.cancel()
        revealing = Task {
            guard await texts.load(until: id), !Task.isCancelled else { return }
            revealed = Reveal(row: rowIds[id] ?? id)
        }
    }

    private func deliver(_ text: String) {
        guard let number else { return }
        let new = OutgoingText(text: text, date: .now, older: Set(texts.items.map(\.id)))
        outgoing.append(new)
        makeRows()
        let previous = sending
        // Not weak: a text is sent even if the user has moved on.
        sending = Task {
            await previous?.value
            do throws(TextSendError) {
                _ = try await transmit(text, number)
                finish(new.id, .sent)
            } catch {
                finish(new.id, .failed(error))
            }
        }
    }

    private func finish(_ id: OutgoingText.ID, _ state: OutgoingText.State) {
        guard let index = outgoing.firstIndex(where: { $0.id == id }) else { return }
        outgoing[index].state = state
        if let landed = outgoing[index].landed, case .failed(let error) = state { reasons[landed] = error }
        settle()
    }

    /// Replaces what was written here with what the phone has.
    private func settle() {
        for index in outgoing.indices where outgoing[index].landed == nil {
            let text = Self.comparable(outgoing[index].text)
            // Only what is newer than everything that was there: scrolling back
            // loads old texts, which can say the same.
            let newer = texts.items.prefix { !outgoing[index].older.contains($0.id) }
            // The oldest that fits, because they are sent in order.
            guard let match = newer.last(where: { $0.mine && rowIds[$0.id] == nil && Self.comparable($0.text) == text }) else { continue }
            outgoing[index].landed = match.id
            rowIds[match.id] = outgoing[index].id.uuidString
            if case .failed(let error) = outgoing[index].state { reasons[match.id] = error }
        }
        outgoing.removeAll { $0.landed != nil && $0.state != .sending }
        makeRows()
    }

    /// The phone leaves out what can't be shown.
    private static func comparable(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    private func makeRows() {
        let new = ThreadRow.rows(texts.items, outgoing: outgoing.filter { $0.landed == nil }, ids: rowIds, reasons: reasons)
        if new != rows { rows = new }
    }
}
