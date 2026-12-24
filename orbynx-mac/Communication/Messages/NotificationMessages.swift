import Foundation

/// Which notifications exist on the phone now. It replaces this Mac's list:
/// what is not in `ids` is gone. A `PhoneNotification` follows for each id.
/// Shared contract with Android.
nonisolated struct NotificationSync: Codable, Equatable, Sendable {
    /// Whether the phone's user lets Orbynx read them. Without, `ids` is empty.
    let access: Bool
    /// Newest first.
    let ids: [String]

    var isValid: Bool {
        ids.count <= PhoneNotification.maxNotifications && Set(ids).count == ids.count && ids.allSatisfy { $0.isHex(PhoneNotification.idLength) }
    }
}

/// One notification of any app on the phone. Private to its user: never log or
/// store it. Its text comes from anyone who can write to that phone, so show it
/// as plain text only.
nonisolated struct PhoneNotification: Codable, Equatable, Identifiable, Sendable {
    /// These limits are a shared contract with Android. In Unicode scalars.
    static let idLength = 32
    static let revisionLength = 16
    static let maxNotifications = 200
    static let maxName = 100
    static let maxTitle = 200
    static let maxText = 4_000
    static let maxMessages = 10
    static let maxMessage = 1_000
    static let maxActions = 5
    static let maxChoices = 5

    nonisolated struct App: Codable, Equatable, Hashable, Identifiable, Sendable {
        /// The Android package name.
        let id: String
        let name: String
        /// The id of its icon.
        var icon: String?
    }

    nonisolated struct Message: Codable, Equatable, Sendable {
        /// `nil` if the app doesn't say.
        let sender: String?
        let text: String
        /// Unix seconds.
        let time: Int64
        /// Written by the phone's user.
        let mine: Bool
    }

    nonisolated struct Action: Codable, Equatable, Identifiable, Sendable {
        nonisolated enum Kind: String, Codable, Sendable {
            case reply
            case button
            /// From a newer phone. Not shown.
            case unknown

            init(from decoder: Decoder) throws {
                self = Kind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
            }
        }

        /// Its position in the notification.
        let id: Int
        let title: String
        let kind: Kind
        /// Answers that the app suggests. Only for `reply`.
        var choices: [String]?
    }

    /// Stays the same when the app changes the notification.
    let id: String
    /// A hash of everything else, except `alerts`.
    let revision: String
    let app: App
    let title: String
    let text: String
    /// The id of a picture, such as the one of the sender.
    var avatar: String?
    /// The last messages of a chat, oldest first. Empty for all others.
    var messages: [Message] = []
    /// Unix seconds.
    let time: Int64
    /// Whether the phone would draw attention to it.
    let alerts: Bool
    /// Whether the user may clear it.
    let clearable: Bool
    var actions: [Action] = []

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        id.isHex(Self.idLength) && revision.isHex(Self.revisionLength)
            && (1...255).contains(app.id.utf8.count) && (1...Self.maxName).contains(app.name.unicodeScalars.count)
            && [app.icon, avatar].allSatisfy { $0?.isHex(Self.idLength) ?? true }
            && title.unicodeScalars.count <= Self.maxTitle && text.unicodeScalars.count <= Self.maxText
            && messages.count <= Self.maxMessages
            && messages.allSatisfy { ($0.sender?.unicodeScalars.count ?? 0) <= Self.maxName && $0.text.unicodeScalars.count <= Self.maxMessage }
            && actions.count <= Self.maxActions && Set(actions.map(\.id)).count == actions.count
            && actions.allSatisfy { action in
                (1...Self.maxName).contains(action.title.unicodeScalars.count)
                    && (action.choices?.count ?? 0) <= Self.maxChoices
                    && (action.choices ?? []).allSatisfy { (1...Self.maxName).contains($0.unicodeScalars.count) }
            }
    }
}

/// Clears exactly the notifications that the user saw.
nonisolated struct ClearNotifications: Codable, Equatable, Sendable {
    /// Chosen by this Mac. The answer repeats it.
    let request: Int
    let ids: [String]
}

/// Presses a button of a notification, or replies if there is a `text`.
nonisolated struct PressNotification: Codable, Equatable, Sendable {
    let request: Int
    let id: String
    /// The one that the user saw. The phone refuses if it has changed since.
    let revision: String
    let action: Int
    let text: String?
}

/// Android brings the notification back by itself.
nonisolated struct SnoozeNotification: Codable, Equatable, Sendable {
    static let maxMinutes = 24 * 60

    let request: Int
    let id: String
    let minutes: Int
}

/// The answer to each of the three above.
nonisolated struct NotificationResult: Codable, Equatable, Sendable {
    nonisolated enum Failure: String, Codable, Sendable {
        /// The phone's user doesn't let Orbynx read notifications.
        case noAccess
        /// There is no such notification any more.
        case gone
        /// The notification is not the one that the user saw.
        case changed
        /// The app wants the phone to be unlocked first.
        case locked
        /// The app didn't take it.
        case failed

        /// A newer phone may know more.
        init(from decoder: Decoder) throws {
            self = Failure(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .failed
        }
    }

    /// How many commands and image requests together the phone accepts at once.
    static let maxOpen = 16

    let request: Int
    /// `nil` if the phone did it. For a reply, that means that the app has it,
    /// not that it was delivered.
    var failure: Failure?
}

/// An app's icon, or the picture of a sender.
nonisolated struct NotificationImage: Codable, Equatable, Sendable {
    /// Width and height, in pixels.
    static let maxSize = 128
    static let maxBytes = 40_000

    /// A hash of the picture, so it is needed only once.
    let id: String
    /// `nil` if the phone doesn't have it any more.
    let png: Data?

    var isValid: Bool { id.isHex(PhoneNotification.idLength) && (png?.count ?? 0) <= Self.maxBytes }
}

private extension String {
    /// Lowercase hex digits, exactly this many.
    nonisolated func isHex(_ length: Int) -> Bool {
        utf8.count == length && utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0) }
    }
}
