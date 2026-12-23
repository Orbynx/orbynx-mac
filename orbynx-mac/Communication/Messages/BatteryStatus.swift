/// How full a phone's battery is, and what it is doing.
nonisolated struct BatteryStatus: Codable, Equatable, Sendable {
    nonisolated enum State: String, Codable, Sendable {
        case charging
        case discharging
        case full
        /// Plugged in but not charging, for example at a charge limit.
        case notCharging
        case unknown
    }

    nonisolated enum Source: String, Codable, Sendable {
        case ac
        case usb
        case wireless
        case dock
    }

    /// Percent, 0 to 100.
    let level: Int
    let state: State
    /// `nil` when nothing is plugged in, or for a source this version doesn't know.
    let source: Source?

    init(level: Int, state: State, source: Source? = nil) {
        (self.level, self.state, self.source) = (level, state, source)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        level = try values.decode(Int.self, forKey: .level)
        state = State(rawValue: try values.decode(String.self, forKey: .state)) ?? .unknown
        source = try values.decodeIfPresent(String.self, forKey: .source).flatMap(Source.init)
    }

    var isValid: Bool { (0...100).contains(level) }
}
