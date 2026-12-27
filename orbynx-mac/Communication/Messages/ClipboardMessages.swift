import Foundation
import OrbynxProtocol

/// Text that was copied on a phone. Private to the phone's user: never log or store it.
nonisolated extension ClipboardText {
    /// Of a text, in UTF-8. A shared contract with Android.
    static let maxBytes = 65_000

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        guard seconds >= 0 else { return false }
        if tooLong { return text.isEmpty }
        return text.utf8.count <= Self.maxBytes && text.contains { !$0.isWhitespace }
    }
}
