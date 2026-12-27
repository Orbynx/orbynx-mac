import Foundation
import Observation
import OrbynxProtocol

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
    /// The user tried to control a phone that doesn't allow it. The page says for a moment what to do.
    private(set) var isExplaining = false
    let display = ScreenDisplay()

    @ObservationIgnored private let source: (any ScreenReceiver) async -> MirrorEnd
    @ObservationIgnored private let onInput: (ControlInput) -> Void
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var explaining: Task<Void, Never>?

    /// - Parameter source: asks the phone, and returns when the video is over.
    ///   Cancelling it must stop the phone. See `DeviceConnections.mirror`.
    /// - Parameter onInput: does something with the phone. See `DeviceConnections.control`.
    init(source: @escaping (any ScreenReceiver) async -> MirrorEnd, onInput: @escaping (ControlInput) -> Void = { _ in }) {
        (self.source, self.onInput) = (source, onInput)
    }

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

    /// Touches, types or presses a button. Does nothing while the screen isn't shown.
    func control(_ input: ControlInput) {
        if isLive { onInput(input) }
    }

    /// `control`, or `nil` while the user can't use the phone here.
    func input(_ access: ControlAccess) -> ((ControlInput) -> Void)? {
        guard isLive, access == .allowed else { return nil }
        return { [weak self] in self?.control($0) }
    }

    /// For the buttons of the phone, while its screen is shown. If they can't
    /// work yet, a press says why: never does nothing happen.
    func keys(_ access: ControlAccess) -> ((PressKey.Key) -> Void)? {
        guard isLive else { return nil }
        guard let input = input(access) else { return { [weak self] _ in self?.explainControl() } }
        return { input(.key($0)) }
    }

    func explainControl(for time: Duration = .seconds(8)) {
        explaining?.cancel()
        isExplaining = true
        explaining = Task { [weak self] in
            try? await Task.sleep(for: time)
            if !Task.isCancelled { self?.isExplaining = false }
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
    private let onInput: (_ deviceId: String, ControlInput) -> Void
    private var mirrors: [String: ScreenMirror] = [:]

    init(
        source: @escaping (_ deviceId: String, any ScreenReceiver) async -> MirrorEnd,
        onInput: @escaping (_ deviceId: String, ControlInput) -> Void = { _, _ in }
    ) {
        (self.source, self.onInput) = (source, onInput)
    }

    func mirror(of deviceId: String) -> ScreenMirror {
        if let mirror = mirrors[deviceId] { return mirror }
        let mirror = ScreenMirror { [source] in await source(deviceId, $0) } onInput: { [onInput] in onInput(deviceId, $0) }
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
