import OrbynxProtocol

nonisolated extension ComputerState {
    /// Of the names of the processor and the product, in characters. A shared contract with Android.
    static let maxTextLength = 100

    /// What a phone hears about even when nobody looks at this Mac there. The
    /// rest changes all the time.
    var essentials: ComputerState {
        var state = ComputerState()
        (state.access, state.sharesFiles) = (access, sharesFiles)
        if hasBattery { state.battery = battery }
        return state
    }
}

nonisolated extension BatteryStatus {
    init(level: Int32, state: State, source: Source = .unspecified) {
        self.init()
        (self.level, self.state, self.source) = (level, state, source)
    }
}
