import OrbynxProtocol

nonisolated extension Subscribe {
    /// Everything that this version understands.
    static let allTopics: [Topic] = [.battery, .screenTime, .notifications, .texts, .mirroring, .control, .calls]

    init(topics: [Topic]) {
        self.init()
        self.topics = topics
    }
}
