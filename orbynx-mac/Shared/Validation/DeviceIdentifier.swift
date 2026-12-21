import Foundation

/// The rule for a device identifier chosen by a remote device: 1–128 ASCII
/// characters from `[A-Za-z0-9-_.]`.
///
/// Pairing and the trusted-device store both apply it to untrusted input, so
/// it lives in one place.
nonisolated enum DeviceIdentifier {
    static let maxLength = 128

    private static let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.".unicodeScalars)

    static func isValid(_ id: String) -> Bool {
        !id.isEmpty
            && id.unicodeScalars.count <= maxLength
            && id.unicodeScalars.allSatisfy(allowed.contains)
    }
}
