/// What a Mac can subscribe to. The raw values are a shared contract with Android.
nonisolated enum ReportTopic: String, CaseIterable, Sendable {
    case battery
    case screenTime
    case notifications
    case texts
}
