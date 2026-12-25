import OrbynxProtocol

nonisolated extension BatteryStatus {
    /// A state or source that this version doesn't know is valid: it reads like
    /// `.unspecified`.
    var isValid: Bool { (0...100).contains(level) }
}
