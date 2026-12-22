import Foundation

/// A device shown in the device list: a read-only snapshot of a
/// `TrustedDevice` record, built by `TrustedDeviceStore`, plus the live status
/// that `DeviceDiscovery` fills in. The fields follow AGENTS.md §8.
nonisolated struct LinkedDevice: Identifiable, Equatable, Sendable {
    /// The raw values are stored in `TrustedDevice`, so never rename one.
    nonisolated enum Kind: String, Sendable {
        case phone
        case tablet

        var symbol: String {
            switch self {
            case .phone: "smartphone"
            case .tablet: "ipad.landscape"
            }
        }
    }

    nonisolated enum Status: Equatable, Sendable {
        /// An encrypted session is open. Not used until reconnecting is built.
        case connected
        /// On this network and answering. A hint: only a handshake proves who it is.
        case reachable
        case offline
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

    /// The first 16 hex digits in groups of four, for display.
    var shortFingerprint: String {
        stride(from: 0, to: min(16, fingerprint.count), by: 4).map { offset in
            let start = fingerprint.index(fingerprint.startIndex, offsetBy: offset)
            return String(fingerprint[start..<fingerprint.index(start, offsetBy: 4)])
        }
        .joined(separator: " ")
    }
}
