import Foundation
import OrbynxProtocol

nonisolated extension NotificationSync {
    var isValid: Bool {
        ids.count <= PhoneNotification.maxNotifications && Set(ids).count == ids.count && ids.allSatisfy { $0.isHex(PhoneNotification.idLength) }
    }
}

nonisolated extension PhoneNotification: @retroactive Identifiable {}
nonisolated extension PhoneNotification.App: @retroactive Identifiable {}
nonisolated extension PhoneNotification.Action: @retroactive Identifiable {}

nonisolated extension PhoneNotification.App {
    var iconOrNil: String? { hasIcon ? icon : nil }
}

nonisolated extension PhoneNotification.Message {
    /// `nil` if the app doesn't say.
    var senderOrNil: String? { hasSender ? sender : nil }
}

/// One notification of any app on the phone. Private to its user: never log or
/// store it. Its text comes from anyone who can write to that phone, so show it
/// as plain text only.
nonisolated extension PhoneNotification {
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

    var avatarOrNil: String? { hasAvatar ? avatar : nil }

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        id.isHex(Self.idLength) && revision.isHex(Self.revisionLength)
            && (1...255).contains(app.id.utf8.count) && (1...Self.maxName).contains(app.name.unicodeScalars.count)
            && [app.iconOrNil, avatarOrNil].allSatisfy { $0?.isHex(Self.idLength) ?? true }
            && title.unicodeScalars.count <= Self.maxTitle && text.unicodeScalars.count <= Self.maxText
            && messages.count <= Self.maxMessages
            && messages.allSatisfy { $0.sender.unicodeScalars.count <= Self.maxName && $0.text.unicodeScalars.count <= Self.maxMessage }
            && actions.count <= Self.maxActions && Set(actions.map(\.id)).count == actions.count
            && actions.allSatisfy { action in
                (1...Self.maxName).contains(action.title.unicodeScalars.count)
                    && action.choices.count <= Self.maxChoices
                    && action.choices.allSatisfy { (1...Self.maxName).contains($0.unicodeScalars.count) }
            }
    }
}

nonisolated extension DismissNotifications {
    init(request: Int32, ids: [String]) {
        self.init()
        (self.request, self.ids) = (request, ids)
    }
}

nonisolated extension PressNotification {
    /// - Parameters:
    ///   - revision: the one that the user saw. The phone refuses if it has changed since.
    ///   - text: to reply. `nil` for a button.
    init(request: Int32, id: String, revision: String, action: Int32, text: String?) {
        self.init()
        (self.request, self.id, self.revision, self.action) = (request, id, revision, action)
        if let text { self.text = text }
    }
}

nonisolated extension SnoozeNotification {
    static let maxMinutes = 24 * 60

    init(request: Int32, id: String, minutes: Int) {
        self.init()
        (self.request, self.id, self.minutes) = (request, id, Int32(minutes))
    }
}

nonisolated extension NotificationResult {
    /// How many commands and image requests together the phone accepts at once.
    static let maxOpen = 16
}

nonisolated extension ImageRequest {
    init(id: String) {
        self.init()
        self.id = id
    }
}

nonisolated extension NotificationImage {
    /// Width and height, in pixels.
    static let maxSize = 128
    static let maxBytes = 40_000

    /// `nil` if the phone doesn't have it any more.
    var pngOrNil: Data? { hasPng ? png : nil }

    var isValid: Bool { id.isHex(PhoneNotification.idLength) && png.count <= Self.maxBytes }
}

private extension String {
    /// Lowercase hex digits, exactly this many.
    nonisolated func isHex(_ length: Int) -> Bool {
        utf8.count == length && utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0) }
    }
}
