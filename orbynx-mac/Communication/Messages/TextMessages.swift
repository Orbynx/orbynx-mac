import Foundation
import OrbynxProtocol

// "Text" is an SMS here, because "message" already means a `PeerMessage`.

nonisolated extension ConversationListRequest {
    /// - Parameter query: only those whose name, number or texts contain it. `nil` for all.
    init(id: Int32, page: PageRequest, query: String? = nil) {
        self.init()
        (self.id, self.page) = (id, page)
        if let query { self.query = query }
    }
}

nonisolated extension ConversationList {
    var page: Page<Conversation> { Page(items: items, next: hasNext ? next : nil, total: Int(total)) }

    var isValid: Bool { page.isValid && items.allSatisfy(\.isValid) }
}

nonisolated extension Conversation: @retroactive Identifiable {}

/// The texts with one number, or with several. Private to the phone's user:
/// never log or store it.
nonisolated extension Conversation {
    /// These limits are a shared contract with Android. In Unicode scalars.
    static let maxRecipients = 20
    static let maxName = 100
    static let maxQuery = 100

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        (1...64).contains(id.utf8.count) && (1...Self.maxRecipients).contains(recipients.count)
            && recipients.allSatisfy { $0.number.isName && $0.nameOrNil?.isName ?? true }
            && text.isValid && unread >= 0
    }
}

nonisolated extension Conversation.Recipient {
    /// From the phone's contacts, if it is there.
    var nameOrNil: String? { hasName ? name : nil }
}

nonisolated extension TextListRequest {
    /// - Parameter conversation: `Conversation.id`.
    init(id: Int32, conversation: String, page: PageRequest) {
        self.init()
        (self.id, self.conversation, self.page) = (id, conversation, page)
    }
}

nonisolated extension TextList {
    var page: Page<TextMessage> { Page(items: items, next: hasNext ? next : nil, total: Int(total)) }

    var isValid: Bool { page.isValid && items.allSatisfy(\.isValid) }
}

nonisolated extension TextMessage: @retroactive Identifiable {}

/// One SMS. Private to the phone's user: never log or store it. It comes from
/// anyone who can write to that phone, so show it as plain text only.
nonisolated extension TextMessage {
    static let maxLength = 4_000

    var isValid: Bool {
        (1...64).contains(id.utf8.count) && text.unicodeScalars.count <= Self.maxLength
            && (0...253_402_300_799).contains(time) // Until the year 9999.
    }
}

nonisolated extension MarkReadRequest {
    /// - Parameters:
    ///   - conversation: `Conversation.id`.
    ///   - text: `TextMessage.id` of the newest one that was seen.
    init(conversation: String, text: String) {
        self.init()
        (self.conversation, self.text) = (conversation, text)
    }
}

nonisolated extension ContactListRequest {
    /// - Parameter query: only those whose name or number contains it. `nil` for all.
    init(id: Int32, page: PageRequest, query: String? = nil) {
        self.init()
        (self.id, self.page) = (id, page)
        if let query { self.query = query }
    }
}

nonisolated extension ContactList {
    var page: Page<PhoneContact> { Page(items: items, next: hasNext ? next : nil, total: Int(total)) }

    var isValid: Bool { page.isValid && items.allSatisfy(\.isValid) }
}

/// One number of a contact. Someone with two numbers is there twice. Private to
/// the phone's user: never log or store it.
nonisolated extension PhoneContact: @retroactive Identifiable {
    public var id: Self { self }
}

nonisolated extension PhoneContact {
    /// Such as "Mobile", in the phone's language.
    var typeOrNil: String? { hasType ? type : nil }

    var isValid: Bool { name.isName && number.isName && typeOrNil?.isName ?? true }
}

nonisolated extension SendTextRequest {
    /// In Unicode scalars.
    static let maxLength = 1_600
    /// How many the phone accepts at once. It sends them one after the other.
    static let maxOpen = 16

    /// - Parameter to: from `number(from:)`.
    init(request: Int32, to: String, text: String) {
        self.init()
        (self.request, self.to, self.text) = (request, to, text)
    }

    /// What a person typed or saved as a phone number, as the phone accepts it,
    /// such as `+15550100` for `+1 (555) 0100`. `nil` if it is something else.
    static func number(from text: String) -> String? {
        let separators = Set("-‑–().,/")
        let number = text.filter { !separators.contains($0) && !$0.isWhitespace }
        let digits = number.hasPrefix("+") ? number.dropFirst() : number[...]
        guard (3...20).contains(digits.count), digits.allSatisfy({ ("0"..."9").contains($0) }) else { return nil }
        return number
    }

    var isValid: Bool {
        Self.number(from: to) == to && text.unicodeScalars.count <= Self.maxLength
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private extension String {
    /// Whether it can be a name or a number.
    nonisolated var isName: Bool { (1...Conversation.maxName).contains(unicodeScalars.count) }
}
