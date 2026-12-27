import Foundation
import Observation
import OrbynxProtocol

/// A text that the user is writing to one or more people, in the dialog.
/// Everyone gets a text of their own.
@Observable
final class NewMessage: Identifiable {
    struct Recipient: Equatable, Identifiable {
        /// As the phone accepts it.
        let number: String
        var name: String?

        var id: String { number }
        var title: String { name ?? number }
    }

    /// Android asks on the phone before an app sends many at once.
    static let maxRecipients = 20

    private(set) var recipients: [Recipient] = []
    /// What the user types to find someone, or a number.
    private(set) var query = ""
    /// The contacts for `query`.
    private(set) var contacts: PagedList<PhoneContact>
    var text = ""
    private(set) var isSending = false
    /// Who did not get it, after an attempt.
    private(set) var failures: [Recipient.ID: TextSendError] = [:]
    /// How many got it, if others did not.
    private(set) var sentCount = 0

    @ObservationIgnored private var searching: Task<Void, Never>?
    @ObservationIgnored private let deviceId: String
    @ObservationIgnored private let source: MessageSource
    @ObservationIgnored private let searchDelay: Duration

    /// - Parameter recipient: who gets it, if the user chose that already.
    init(deviceId: String, source: MessageSource, to recipient: Recipient? = nil, searchDelay: Duration = .milliseconds(150)) {
        (self.deviceId, self.source, self.searchDelay) = (deviceId, source, searchDelay)
        contacts = Self.contacts(of: deviceId, matching: nil, source)
        if let recipient { recipients = [recipient] }
        contacts.reload()
    }

    private static func contacts(of deviceId: String, matching query: String?, _ source: MessageSource) -> PagedList<PhoneContact> {
        PagedList(pageSize: 50) { page throws(FileListError) in try await source.contacts(deviceId, query, page) }
    }

    // MARK: - Recipients

    /// The number that the user typed. `nil` if it isn't one, or is there already.
    var typedNumber: String? { SendTextRequest.number(from: query).flatMap { number in isAdded(number) ? nil : number } }

    var isFull: Bool { recipients.count >= Self.maxRecipients }

    func isAdded(_ number: String) -> Bool {
        SendTextRequest.number(from: number).map { number in recipients.contains { $0.number == number } } ?? false
    }

    /// Finds contacts once the user stops typing. The last ones stay until then.
    func search(_ text: String) {
        guard text != query else { return }
        query = text
        searching?.cancel()
        let wanted = String(String.UnicodeScalarView(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(Conversation.maxQuery)))
        searching = Task {
            try? await Task.sleep(for: searchDelay)
            guard !Task.isCancelled else { return }
            let list = Self.contacts(of: deviceId, matching: wanted.isEmpty ? nil : wanted, source)
            list.reload()
            await list.finish()
            guard !Task.isCancelled else { return list.stop() }
            contacts.stop()
            contacts = list
        }
    }

    /// Adds a contact, or takes them away again.
    func toggle(_ contact: PhoneContact) {
        guard let number = SendTextRequest.number(from: contact.number) else { return }
        if isAdded(number) { remove(number) } else { add(Recipient(number: number, name: contact.name)) }
    }

    /// Return was pressed: adds the number that was typed, or else the first
    /// contact that was found for it.
    func addTyped() {
        if let number = typedNumber {
            let name = contacts.items.first { SendTextRequest.number(from: $0.number) == number }?.name
            add(Recipient(number: number, name: name))
        } else if !query.isEmpty, let contact = contacts.items.first(where: { !isAdded($0.number) && matches($0) }) {
            toggle(contact)
        }
    }

    /// The contacts may still be those of what was typed before.
    private func matches(_ contact: PhoneContact) -> Bool {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return contact.name.localizedCaseInsensitiveContains(wanted) || contact.number.contains(wanted)
    }

    private func add(_ recipient: Recipient) {
        guard !isFull, !isSending else { return }
        recipients.append(recipient)
        search("")
    }

    func remove(_ id: Recipient.ID) {
        guard !isSending else { return }
        recipients.removeAll { $0.id == id }
        failures[id] = nil
    }

    func removeLast() {
        if let last = recipients.last { remove(last.id) }
    }

    // MARK: - Sending

    private var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var isTooLong: Bool { trimmedText.unicodeScalars.count > SendTextRequest.maxLength }

    /// A number that was typed but not added counts too.
    var canSend: Bool { !isSending && !(recipients.isEmpty && typedNumber == nil) && !trimmedText.isEmpty && !isTooLong }

    /// Sends it to one after the other. Those who got it leave the list, so
    /// that sending again never reaches them twice.
    ///
    /// - Returns: who got it and in which conversation, or `nil` if someone did not.
    func send() async -> [(number: String, conversation: Conversation.ID?)]? {
        guard canSend else { return nil }
        if typedNumber != nil { addTyped() }
        (isSending, failures, sentCount) = (true, [:], 0)
        defer { isSending = false }
        let text = trimmedText
        var sent: [(number: String, conversation: Conversation.ID?)] = []
        for recipient in recipients {
            do throws(TextSendError) {
                sent.append((recipient.number, try await source.send(deviceId, text, recipient.number)))
            } catch {
                failures[recipient.id] = error
            }
        }
        guard !failures.isEmpty else { return sent }
        recipients.removeAll { failures[$0.id] == nil }
        sentCount = sent.count
        return nil
    }
}
