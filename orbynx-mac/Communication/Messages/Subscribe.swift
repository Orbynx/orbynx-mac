import OrbynxProtocol

nonisolated extension Subscribe {
    /// Everything that this version understands. `computer` goes the other way:
    /// the phone answers it with `watchComputer`, and gets this Mac's state.
    static let allTopics: [Topic] = [.battery, .screenTime, .notifications, .texts, .mirroring, .control, .calls, .clipboard, .computer, .offers]

    init(topics: [Topic]) {
        self.init()
        self.topics = topics
    }
}
