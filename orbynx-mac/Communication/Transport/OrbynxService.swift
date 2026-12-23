import Foundation

/// How this Mac recognizes linked phones with Bonjour. Phones announce
/// themselves. Shared contract with Android.
///
/// The service name says which device it might be. It proves nothing: anyone
/// on the network can advertise any name.
nonisolated enum OrbynxService {
    /// Also listed under `NSBonjourServices` in `Info.plist`.
    static let type = "_orbynx._tcp"
    private static let nameLength = 16

    /// The name a phone announces: the first 16 hex digits of its identity
    /// fingerprint.
    static func name(fingerprint: String) -> String { String(fingerprint.prefix(nameLength)) }

    /// The name a device chose. Bonjour adds " (2)" to a name that is taken.
    static func originalName(_ advertised: String) -> String {
        let rest = advertised.dropFirst(nameLength)
        return rest.hasPrefix(" (") ? String(advertised.prefix(nameLength)) : advertised
    }
}
