import Foundation
import Observation

/// The mirroring of one phone: what its page shows, and the way to start and
/// stop it. It goes on while the user looks at another page.
@Observable
final class ScreenMirror {
    enum State: Equatable {
        case idle
        /// The phone asks its user.
        case waiting
        case live(since: Date)
        case ended(MirrorEnd)
    }

    private(set) var state = State.idle
    /// Of the screen that is shown, or was shown last.
    private(set) var shape = ScreenShape.typical
    let display = ScreenDisplay()

    @ObservationIgnored private let source: (any ScreenReceiver) async -> MirrorEnd
    @ObservationIgnored private var task: Task<Void, Never>?

    /// - Parameter source: asks the phone, and returns when the video is over.
    ///   Cancelling it must stop the phone. See `DeviceConnections.mirror`.
    init(source: @escaping (any ScreenReceiver) async -> MirrorEnd) { self.source = source }

    var isLive: Bool { if case .live = state { true } else { false } }
    var isRunning: Bool { isLive || state == .waiting }

    /// Does nothing if it runs already.
    func start() {
        guard !isRunning else { return }
        state = .waiting
        let run = display.start()
        let decoder = ScreenDecoder { [display, weak self] picture, shape in
            display.show(picture, of: run)
            if let shape { Task { @MainActor [weak self] in self?.shows(shape, run: run) } }
        }
        currentRun = run
        task = Task { [weak self, source] in
            let end = await source(decoder)
            self?.ended(end, run: run)
        }
    }

    /// Also takes back the question on the phone.
    func stop() {
        guard isRunning else { return }
        task?.cancel()
        ended(.cancelled, run: currentRun)
    }

    /// A picture or an end can arrive after a stop, even after a new start.
    @ObservationIgnored private var currentRun = 0

    private func shows(_ shape: ScreenShape, run: Int) {
        guard run == currentRun, isRunning else { return }
        self.shape = shape
        if !isLive { state = .live(since: .now) }
    }

    private func ended(_ end: MirrorEnd, run: Int) {
        guard run == currentRun, isRunning else { return }
        display.clear()
        task = nil
        state = end == .cancelled ? .idle : .ended(end)
    }
}

/// The mirroring of each device.
final class ScreenMirrors {
    private let source: (_ deviceId: String, any ScreenReceiver) async -> MirrorEnd
    private var mirrors: [String: ScreenMirror] = [:]

    init(source: @escaping (_ deviceId: String, any ScreenReceiver) async -> MirrorEnd) { self.source = source }

    func mirror(of deviceId: String) -> ScreenMirror {
        if let mirror = mirrors[deviceId] { return mirror }
        let mirror = ScreenMirror { [source] in await source(deviceId, $0) }
        mirrors[deviceId] = mirror
        return mirror
    }

    func stopAll(except kept: Set<String> = []) {
        for (id, mirror) in mirrors where !kept.contains(id) { mirror.stop() }
    }

    /// Forgets what belongs to devices that were removed.
    func keep(only ids: [String]) {
        for (id, mirror) in mirrors where !ids.contains(id) { mirror.stop() }
        mirrors = mirrors.filter { ids.contains($0.key) }
    }
}
