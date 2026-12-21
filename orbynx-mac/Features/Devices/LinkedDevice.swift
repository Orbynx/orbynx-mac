import Foundation

/// A device shown in the device list.
///
/// UI model only: the trusted-device store does not exist yet, so the list
/// is filled with `LinkedDevice.mocks`. The fields follow AGENTS.md §8 so
/// the store can map onto this type later.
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
        case connected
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
    let status: Status

    /// The first 16 hex digits in groups of four, for display.
    var shortFingerprint: String {
        stride(from: 0, to: min(16, fingerprint.count), by: 4).map { offset in
            let start = fingerprint.index(fingerprint.startIndex, offsetBy: offset)
            return String(fingerprint[start..<fingerprint.index(start, offsetBy: 4)])
        }
        .joined(separator: " ")
    }
}

extension LinkedDevice {
    /// Sample devices until the trusted-device store exists.
    static let mocks: [LinkedDevice] = {
        let now = Date()
        return [
            LinkedDevice(
                id: "android-7f3a9c21",
                name: "Pixel 9 Pro",
                model: "Google Pixel 9 Pro",
                platform: "Android 16",
                kind: .phone,
                fingerprint: DeviceIdentity.fingerprint(ofPublicKeyData: Data("mock-pixel".utf8)),
                pairedAt: now.addingTimeInterval(-86_400 * 21),
                lastConnectedAt: now,
                status: .connected
            ),
            LinkedDevice(
                id: "android-21bd04e8",
                name: "Galaxy S25",
                model: "Samsung Galaxy S25 Ultra",
                platform: "Android 15",
                kind: .phone,
                fingerprint: DeviceIdentity.fingerprint(ofPublicKeyData: Data("mock-galaxy".utf8)),
                pairedAt: now.addingTimeInterval(-86_400 * 64),
                lastConnectedAt: now.addingTimeInterval(-60 * 42),
                status: .reachable
            ),
            LinkedDevice(
                id: "android-c90e5f17",
                name: "Galaxy Tab S10",
                model: "Samsung Galaxy Tab S10+",
                platform: "Android 15",
                kind: .tablet,
                fingerprint: DeviceIdentity.fingerprint(ofPublicKeyData: Data("mock-tab".utf8)),
                pairedAt: now.addingTimeInterval(-86_400 * 120),
                lastConnectedAt: now.addingTimeInterval(-86_400 * 3),
                status: .offline
            ),
        ]
    }()
}
