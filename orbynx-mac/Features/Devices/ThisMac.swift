import Darwin
import Foundation
import OrbynxProtocol

extension DeviceDescription {
    private static let installationIdKey = "orbynx.installation-id"

    /// This Mac, as linked phones see it.
    ///
    /// The id is random and made once per installation, not a hardware id. It
    /// identifies nothing by itself: this Mac's identity is its public key.
    static func thisMac(
        defaults: UserDefaults = .standard, computerName: String? = Host.current().localizedName
    ) -> DeviceDescription {
        let saved = defaults.string(forKey: installationIdKey).flatMap { DeviceIdentifier.isValid($0) ? $0 : nil }
        let id = saved ?? UUID().uuidString.lowercased()
        if saved == nil { defaults.set(id, forKey: installationIdKey) }
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return DeviceDescription(
            id: id,
            name: displayName(computerName ?? ""),
            model: hardwareModel(),
            os: "macOS \(version.majorVersion).\(version.minorVersion)",
            kind: .computer
        )
    }

    /// `name` within the rules the phone checks: 1–100 characters, none of
    /// them control characters.
    private static func displayName(_ name: String) -> String {
        let printable = String(String.UnicodeScalarView(name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        let trimmed = printable.trimmingCharacters(in: .whitespacesAndNewlines).prefix(DeviceDetails.maxTextLength)
        return trimmed.isEmpty ? "Mac" : String(trimmed)
    }

    /// Such as "Mac15,3".
    private static func hardwareModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "Mac" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return "Mac" }
        return String(cString: bytes)
    }
}
