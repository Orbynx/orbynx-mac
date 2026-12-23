import Foundation

/// A device shown in the device list: a read-only snapshot of a
/// `TrustedDevice` record, built by `TrustedDeviceStore`, plus the live status
/// that `DeviceConnections` fills in. The fields follow AGENTS.md §8.
nonisolated struct LinkedDevice: Identifiable, Equatable, Sendable {
    /// The raw values are stored in `TrustedDevice`, so never rename one.
    nonisolated enum Kind: String, Sendable {
        case phone
        case tablet

        var title: String {
            switch self {
            case .phone: "Phone"
            case .tablet: "Tablet"
            }
        }

        var symbol: String {
            switch self {
            case .phone: "smartphone"
            case .tablet: "ipad.landscape"
            }
        }
    }

    nonisolated enum Status: Equatable, Sendable {
        /// An encrypted session is open: the device proved its identity.
        case connected
        /// It just appeared on this network, and this Mac is connecting to it.
        case connecting
        case offline
        /// Its user removed this Mac there. It must be linked again.
        case removed
    }

    let id: String
    let name: String
    let model: String
    let platform: String
    let kind: Kind
    /// Lowercase hex SHA-256 of the device's public identity key.
    let fingerprint: String
    let pairedAt: Date
    let lastConnectedAt: Date?
    var status: Status = .offline
    /// When the device was last known to be there. Linking counts.
    var lastSeenAt: Date?
    /// The last battery status since Orbynx opened. Old unless `status` is `connected`.
    var battery: BatteryStatus?
    /// The last screen time since Orbynx opened. Old unless `status` is `connected`.
    var screenTime: ScreenTime?

    /// When the device was last known to be there, for display.
    var lastSeenText: String {
        guard status == .offline || status == .removed, let lastSeenAt else { return "Now" }
        return lastSeenAt.formatted(.relative(presentation: .named))
    }

    /// The first 16 hex digits in groups of four, for display.
    var shortFingerprint: String { Self.grouped(fingerprint.prefix(16)) }

    /// All 64 hex digits in groups of four, for display.
    var fullFingerprint: String { Self.grouped(fingerprint[...]) }

    private static func grouped(_ hex: Substring) -> String {
        stride(from: 0, to: hex.count, by: 4)
            .map { String(hex.dropFirst($0).prefix(4)) }
            .joined(separator: " ")
    }
}
