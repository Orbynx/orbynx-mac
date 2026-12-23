/// What a device says about itself. Untrusted until validated.
nonisolated struct DeviceDescription: Codable, Equatable, Sendable {
    var id: String
    var name: String
    var model: String
    var os: String
    /// `phone` or `tablet` from Android, `computer` from a Mac.
    var kind: String
}
