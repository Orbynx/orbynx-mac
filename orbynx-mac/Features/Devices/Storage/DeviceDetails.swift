import Foundation

/// What a device reports about itself when it pairs: the descriptive fields
/// of a trusted device (AGENTS.md §8).
///
/// It arrives from the network, so it is untrusted until `validated()`
/// succeeds. It identifies nothing: identity is the public key.
nonisolated struct DeviceDetails: Equatable, Sendable {
    /// Longest accepted name, model or operating system, in characters.
    static let maxTextLength = 100

    /// Name the user sees, such as "Pixel 9 Pro".
    var name: String
    /// Hardware model, such as "Google Pixel 9 Pro".
    var model: String
    /// Operating system and version, such as "Android 16".
    var operatingSystem: String
    var kind: LinkedDevice.Kind

    /// A copy with each text field trimmed of whitespace.
    ///
    /// - Throws: `invalidField` if a trimmed field is empty, longer than
    ///   `maxTextLength` characters, or contains a control character (such
    ///   as a line break).
    func validated() throws(TrustedDeviceStoreError) -> DeviceDetails {
        DeviceDetails(
            name: try Self.validatedText(name, field: "name"),
            model: try Self.validatedText(model, field: "model"),
            operatingSystem: try Self.validatedText(operatingSystem, field: "operating system"),
            kind: kind
        )
    }

    private static func validatedText(_ text: String, field: String) throws(TrustedDeviceStoreError) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= maxTextLength,
              trimmed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
        else { throw .invalidField(field) }
        return trimmed
    }
}
