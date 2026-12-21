@testable import orbynx_mac

extension DeviceDetails {
    /// Valid details for tests that do not care about them.
    nonisolated static let sample = DeviceDetails(
        name: "Pixel 9 Pro",
        model: "Google Pixel 9 Pro",
        operatingSystem: "Android 16",
        kind: .phone
    )
}
