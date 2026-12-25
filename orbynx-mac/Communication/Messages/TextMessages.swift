import Foundation

// "Text" is an SMS here, because "message" already means a `PeerMessage`.

/// The phone's texts changed, or the access to them did. Time to list again
/// what is shown. Shared contract with Android.
nonisolated struct TextsChange: Codable, Equatable, Sendable {
    /// Whether the phone's user lets Orbynx read them.
    let access: Bool
}

/// Asks for the phone's conversations, the newest first. Shared contract with
/// Android.
nonisolated struct ConversationListRequest: Codable, Equatable, Sendable {
    /// Chosen by this Mac, from the same numbers as `FileListRequest.id`. The
    /// answer repeats it.
    let id: Int
    let page: PageRequest
    /// Only those whose name, number or texts contain it. `nil` for all.
    var query: String?
}

/// The answer to a `ConversationListRequest`. The other one is a `FileListFailure`.
nonisolated struct ConversationList: Codable, Equatable, Sendable {
    let id: Int
    let page: Page<Conversation>

    var isValid: Bool { page.isValid && page.items.allSatisfy(\.isValid) }
}

/// The texts with one number, or with several. Private to the phone's user:
/// never log or store it.
nonisolated struct Conversation: Codable, Equatable, Identifiable, Sendable {
    /// These limits are a shared contract with Android. In Unicode scalars.
    static let maxRecipients = 20
    static let maxName = 100
    static let maxQuery = 100

    nonisolated struct Recipient: Codable, Hashable, Sendable {
        /// As the phone has it. A name for senders such as banks.
        let number: String
        /// From the phone's contacts, if it is there.
        var name: String?
    }

    /// For `TextListRequest.conversation`. Only the phone knows what it means.
    let id: String
    let recipients: [Recipient]
    /// The newest text. In a search, the newest that was found.
    let text: TextMessage
    /// How many texts the phone's user has not read.
    let unread: Int
    /// Whether a text can be sent to it: one recipient, with a phone number.
    let canReply: Bool

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        (1...64).contains(id.utf8.count) && (1...Self.maxRecipients).contains(recipients.count)
            && recipients.allSatisfy { $0.number.isName && $0.name?.isName ?? true }
            && text.isValid && unread >= 0
    }
}

/// Asks for the texts of one conversation, the newest first. Shared contract
/// with Android.
nonisolated struct TextListRequest: Codable, Equatable, Sendable {
    /// Chosen by this Mac, from the same numbers as `FileListRequest.id`. The
    /// answer repeats it.
    let id: Int
    /// `Conversation.id`.
    let conversation: String
    let page: PageRequest
}

/// The answer to a `TextListRequest`. The other one is a `FileListFailure`.
nonisolated struct TextList: Codable, Equatable, Sendable {
    let id: Int
    let page: Page<TextMessage>

    var isValid: Bool { page.isValid && page.items.allSatisfy(\.isValid) }
}

/// One SMS. Private to the phone's user: never log or store it. It comes from
/// anyone who can write to that phone, so show it as plain text only.
nonisolated struct TextMessage: Codable, Equatable, Identifiable, Sendable {
    static let maxLength = 4_000

    nonisolated enum State: String, Codable, Sendable {
        case sending
        case failed
    }

    let id: String
    let text: String
    /// Unix seconds.
    let time: Int64
    /// Sent from the phone.
    let mine: Bool
    /// `nil` if it arrived or was sent.
    let state: State?

    init(id: String, text: String, time: Int64, mine: Bool, state: State? = nil) {
        (self.id, self.text, self.time, self.mine, self.state) = (id, text, time, mine, state)
    }

    /// A newer phone may know more states.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        text = try values.decode(String.self, forKey: .text)
        time = try values.decode(Int64.self, forKey: .time)
        mine = try values.decode(Bool.self, forKey: .mine)
        state = try values.decodeIfPresent(String.self, forKey: .state).flatMap(State.init)
    }

    var isValid: Bool {
        (1...64).contains(id.utf8.count) && text.unicodeScalars.count <= Self.maxLength
            && (0...253_402_300_799).contains(time) // Until the year 9999.
    }
}

/// This Mac's user has seen a conversation: its texts up to `text` count as
/// read. It has no answer, but `TextsChange` follows if that changed something.
/// Shared contract with Android.
nonisolated struct MarkReadRequest: Codable, Equatable, Sendable {
    /// `Conversation.id`.
    let conversation: String
    /// `TextMessage.id` of the newest one that was seen.
    let text: String
}

/// Asks for the phone's contacts with a phone number, by name. Shared contract
/// with Android.
nonisolated struct ContactListRequest: Codable, Equatable, Sendable {
    /// Chosen by this Mac, from the same numbers as `FileListRequest.id`. The
    /// answer repeats it.
    let id: Int
    let page: PageRequest
    /// Only those whose name or number contains it. `nil` for all.
    var query: String?
}

/// The answer to a `ContactListRequest`. The other one is a `FileListFailure`.
nonisolated struct ContactList: Codable, Equatable, Sendable {
    let id: Int
    let page: Page<PhoneContact>

    var isValid: Bool { page.isValid && page.items.allSatisfy(\.isValid) }
}

/// One number of a contact. Someone with two numbers is there twice. Private to
/// the phone's user: never log or store it.
nonisolated struct PhoneContact: Codable, Hashable, Identifiable, Sendable {
    let name: String
    let number: String
    /// Such as "Mobile", in the phone's language.
    var type: String?

    var id: Self { self }

    var isValid: Bool { name.isName && number.isName && type?.isName ?? true }
}

/// Asks the phone to send a text. Shared contract with Android.
nonisolated struct SendTextRequest: Codable, Equatable, Sendable {
    /// In Unicode scalars.
    static let maxLength = 1_600
    /// How many the phone accepts at once. It sends them one after the other.
    static let maxOpen = 16

    /// Chosen by this Mac. The answer repeats it.
    let request: Int
    /// 3 to 20 digits, which can start with a plus. See `number(from:)`.
    let to: String
    let text: String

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

/// The answer to a `SendTextRequest`.
nonisolated struct SendTextResult: Codable, Equatable, Sendable {
    nonisolated enum Failure: String, Codable, Sendable {
        /// The phone's user doesn't let Orbynx send texts.
        case noAccess
        /// No mobile network, such as in airplane mode.
        case noService
        /// Android or the mobile network refused it.
        case failed
        /// Nobody said whether it was sent. It may have been.
        case unconfirmed
    }

    let request: Int
    /// The `Conversation.id` it is in, if the phone knows it.
    let conversation: String?
    /// `nil` if the mobile network took the text. That doesn't mean that it arrived.
    let failure: Failure?

    init(request: Int, conversation: String? = nil, failure: Failure? = nil) {
        (self.request, self.conversation, self.failure) = (request, conversation, failure)
    }

    /// A newer phone may know more failures.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        request = try values.decode(Int.self, forKey: .request)
        conversation = try values.decodeIfPresent(String.self, forKey: .conversation)
        failure = try values.decodeIfPresent(String.self, forKey: .failure).map { Failure(rawValue: $0) ?? .failed }
    }
}

private extension String {
    /// Whether it can be a name or a number.
    nonisolated var isName: Bool { (1...Conversation.maxName).contains(unicodeScalars.count) }
}
