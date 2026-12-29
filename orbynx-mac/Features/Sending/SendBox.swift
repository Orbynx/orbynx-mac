import Foundation
import Observation
import OrbynxProtocol

/// Where the user collects files for a phone, and what is on its way.
/// `SendBoxPanel` shows it. It goes on while the box is closed.
@Observable
final class SendBox {
    /// What the user collected, in the order it came.
    private(set) var files: [BoxFile] = []
    /// The oldest first. Those that are over stay until the user has seen them.
    private(set) var sendings: [Sending] = []
    /// What the user picked. It can be gone by now: use `device`.
    private var pickedDeviceId: String?

    /// Something went wrong, or the phone's user said no.
    @ObservationIgnored var onProblem: () -> Void = {}
    @ObservationIgnored private var tasks: [Sending.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private let source: OfferSource

    /// Whether a device can get files now.
    enum Readiness {
        case ready
        case offline
        /// Its app doesn't know this yet.
        case outdated
    }

    init(source: OfferSource) { self.source = source }

    // MARK: - Files

    /// Adds files and folders, but none twice.
    ///
    /// - Parameter copy: the folder they are in, if Orbynx made it for them.
    func add(_ urls: [URL], copy: TemporaryCopy? = nil) async {
        for file in await BoxFile.read(urls, copy: copy) where !files.contains(where: { $0.url == file.url }) { files.append(file) }
    }

    func remove(_ id: BoxFile.ID) { files.removeAll { $0.id == id } }

    func clear() { files = [] }

    /// Of all files. Folders have no known size.
    var size: Int64 { files.reduce(0) { $0 + ($1.size ?? 0) } }

    // MARK: - Devices

    var devices: [LinkedDevice] { source.devices() }

    /// Who gets the files: what the user picked, otherwise the first that is ready.
    var device: LinkedDevice? {
        let devices = devices
        return devices.first { $0.id == pickedDeviceId } ?? devices.first { readiness(of: $0) == .ready } ?? devices.first
    }

    func pick(_ id: LinkedDevice.ID) { pickedDeviceId = id }

    func readiness(of device: LinkedDevice) -> Readiness {
        guard device.status == .connected else { return .offline }
        return source.session(device.id) == nil ? .outdated : .ready
    }

    var canSend: Bool { !files.isEmpty && device.map { readiness(of: $0) == .ready } == true }

    // MARK: - Sending

    /// Sends what is in the box to `device`, and empties it for the next files.
    func send() {
        guard canSend, let device else { return }
        start(Sending(files: files, to: device))
        files = []
    }

    /// Sends the same files again, as a new offer.
    func retry(_ id: Sending.ID) {
        guard let old = sendings.first(where: { $0.id == id }), old.state.isOver,
              let device = devices.first(where: { $0.id == old.deviceId }) else { return }
        dismiss(id)
        start(Sending(files: old.files, to: device))
    }

    /// Stops it if it isn't over, and takes it off the list. The phone keeps what is complete.
    func dismiss(_ id: Sending.ID) {
        tasks.removeValue(forKey: id)?.cancel()
        sendings.removeAll { $0.id == id }
    }

    /// The user has seen what became of them.
    func removeFinished() {
        sendings.removeAll { if case .finished = $0.state { true } else { false } }
    }

    /// The user removed a device.
    func forget(_ deviceId: String) {
        for sending in sendings where sending.deviceId == deviceId { dismiss(sending.id) }
    }

    /// Of everything on its way together, from 0 to 1. `nil` if nothing is.
    var progress: Double? {
        let running = sendings.filter { $0.state == .sending }
        let total = running.reduce(0.0) { $0 + Double($1.total ?? 0) }
        guard total > 0 else { return nil }
        return min(1, running.reduce(0.0) { $0 + Double($1.sent) } / total)
    }

    private func start(_ sending: Sending) {
        sendings.append(sending)
        tasks[sending.id] = Task { [weak self, source] in
            // A phone takes one offer at a time.
            await sending.run(from: source) { [weak self] in
                self?.sendings.first { $0.deviceId == sending.deviceId && !$0.state.isOver }?.id == sending.id
            }
            guard let self, !Task.isCancelled else { return }
            tasks[sending.id] = nil
            switch sending.state {
            case .declined, .stopped, .failed: onProblem()
            default: break
            }
        }
    }
}
