import AppKit
import Foundation
import Observation
import OrbynxProtocol

/// Every download since the app was opened, from all phones. It decides which
/// ones run, and goes on by itself when a phone connects again.
///
/// Names and paths are private: the list is never saved or logged.
@Observable
final class DownloadManager {
    /// The newest first.
    private(set) var downloads: [Download] = []
    /// The ones since nothing was left to do, for the progress of all.
    private var batch: Set<Download.ID> = []

    @ObservationIgnored private var source: DownloadSource?
    /// The session of each phone that can be asked, without those that a download saw ending.
    @ObservationIgnored private var sessions: [String: UUID] = [:]
    @ObservationIgnored private var tasks: [Download.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var ticker: Task<Void, Never>?
    /// Keeps the Mac from sleeping during a download.
    @ObservationIgnored private var activity: (any NSObjectProtocol)?
    /// How often `tick` ran since something arrived from each phone. Not a
    /// time: that would go on while the Mac sleeps or the app is stuck.
    @ObservationIgnored private var silentTicks: [String: Int] = [:]
    /// Sessions in a row that ended without anything having arrived, and the last of them.
    @ObservationIgnored private var lostSessions: [String: (count: Int, last: UUID)] = [:]
    @ObservationIgnored private let maxSilentTicks: Int
    @ObservationIgnored private let openFile: (URL) -> Bool
    @ObservationIgnored private let showInFinder: (URL) -> Void

    /// From each phone at once. The phone sends one file after the other, but
    /// the next one is ready without waiting for the network. With the
    /// requests of a folder, it stays below `FileDownloadRequest.maxOpen`.
    private static let atOnce = 3
    private static let tickInterval = Duration.milliseconds(200)

    /// - Parameter patience: how long a connected phone may send nothing.
    init(
        patience: Duration = .seconds(30),
        openFile: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) },
        showInFinder: @escaping (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    ) {
        maxSilentTicks = Int(patience / Self.tickInterval)
        (self.openFile, self.showInFinder) = (openFile, showInFinder)
    }

    /// Follows which phones are connected, until the task is cancelled.
    func run(from source: DownloadSource) async {
        self.source = source
        for await sessions in Observations({ source.sessions() }) {
            if Task.isCancelled { return }
            self.sessions = sessions
            startNext()
        }
    }

    // MARK: - What the user does

    func start(_ entries: [FileEntry], in path: [String], of device: LinkedDevice, to location: DownloadLocation) {
        if !isActive { batch = [] }
        let new = entries.map { Download(entry: $0, in: path, of: device, to: location) }
        batch.formUnion(new.map(\.id))
        downloads.insert(contentsOf: new.reversed(), at: 0)
        startNext()
    }

    func pause(_ download: Download) {
        guard download.state.isRunning || download.state == .waiting else { return }
        download.state = .paused
        tasks[download.id]?.cancel()
    }

    /// Goes on after a pause, or tries again.
    func resume(_ download: Download) {
        switch download.state {
        case .paused: break
        // What is on the disk may be the problem.
        case .failed(.notSaved): download.discard()
        case .failed, .cancelled: break
        default: return
        }
        if !isActive { batch = [] }
        batch.insert(download.id)
        lostSessions[download.deviceId] = nil
        download.state = .waiting
        startNext()
    }

    /// Stops it and deletes what has arrived.
    func cancel(_ download: Download) {
        guard download.state.isOpen else { return }
        download.state = .cancelled
        batch.remove(download.id)
        if let task = tasks[download.id] { task.cancel() } else { download.discard() }
    }

    /// Takes it off the list. A finished file stays where it is.
    func remove(_ download: Download) {
        cancel(download)
        if tasks[download.id] == nil { download.discard() }
        downloads.removeAll { $0.id == download.id }
    }

    /// Takes everything off the list that is over.
    func clear() {
        for download in downloads where !download.state.isOpen { remove(download) }
    }

    /// Opens it with the app for its type, or shows it if there is none.
    /// - Returns: `false` if it is no longer there.
    @discardableResult
    func open(_ download: Download) -> Bool {
        guard let saved = download.saved, saved.exists else { return false }
        if !openFile(saved.url) { showInFinder(saved.url) }
        return true
    }

    /// - Returns: `false` if it is no longer there.
    @discardableResult
    func reveal(_ download: Download) -> Bool {
        guard let saved = download.saved, saved.exists else { return false }
        showInFinder(saved.url)
        return true
    }

    // MARK: - Around it

    /// Forgets the downloads of devices that were removed.
    func keep(only deviceIds: [String]) {
        for download in downloads where !deviceIds.contains(download.deviceId) { remove(download) }
    }

    /// The app quits: deletes everything that is not complete.
    func discardUnfinished() {
        for download in downloads { download.discardNow() }
    }

    /// Something runs, or will once its phone is there.
    var isActive: Bool { downloads.contains { $0.state.isRunning || $0.state == .waiting } }

    var canClear: Bool { downloads.contains { !$0.state.isOpen } }

    /// Of all downloads together, from 0 to 1. `nil` when there is nothing to do.
    var progress: Double? {
        guard isActive else { return nil }
        let all = downloads.filter { batch.contains($0.id) }
        guard !all.isEmpty else { return 0 }
        // By size, but even an empty file counts a little.
        let weights = all.map { Double($0.total ?? 0) + 50_000 }
        let done = zip(all, weights).reduce(0) { $0 + ($1.0.progress ?? 0) * $1.1 }
        return done / weights.reduce(0, +)
    }

    // MARK: - Running

    private func startNext() {
        if let source {
            for (deviceId, session) in sessions {
                let running = downloads.count { $0.deviceId == deviceId && tasks[$0.id] != nil }
                let next = downloads.reversed().filter { $0.deviceId == deviceId && $0.state == .waiting && tasks[$0.id] == nil }
                if running == 0 { silentTicks[deviceId] = 0 }
                for download in next.prefix(max(0, Self.atOnce - running)) { run(download, from: source, in: session) }
            }
        }
        if tasks.isEmpty {
            ticker?.cancel()
            ticker = nil
            activity.map(ProcessInfo.processInfo.endActivity)
            activity = nil
        } else if ticker == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Downloading files from a phone")
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    self?.tick()
                    try? await Task.sleep(for: Self.tickInterval)
                }
            }
        }
    }

    private func run(_ download: Download, from source: DownloadSource, in session: UUID) {
        download.state = .loading
        tasks[download.id] = Task {
            var failure: FileTransferError?
            do throws(FileTransferError) { try await download.run(from: source) } catch { failure = error }
            tasks[download.id] = nil
            ended(download, in: session, with: failure)
            startNext()
        }
    }

    private func ended(_ download: Download, in session: UUID, with failure: FileTransferError?) {
        guard let failure else {
            lostSessions[download.deviceId] = nil
            download.state = .finished
            return
        }
        guard download.state.isRunning else {
            // The user stopped it, or it was `timedOut`. If the user wants it again already, it goes on.
            if download.state == .cancelled || !downloads.contains(where: { $0.id == download.id }) { download.discard() }
            return
        }
        switch failure {
        case .offline, .disconnected:
            // `run` tells when the phone is back. It may be back already, with another session.
            if sessions[download.deviceId] == session { sessions[download.deviceId] = nil }
            download.state = .waiting
            if failure == .disconnected { lost(session, with: download.deviceId) }
        case .cancelled:
            download.state = .waiting
        default:
            download.state = .failed(failure)
        }
    }

    /// A phone app that doesn't know downloads ends the session when it is
    /// asked. Asking again each time would never stop.
    private func lost(_ session: UUID, with deviceId: String) {
        let lost = lostSessions[deviceId]
        guard lost?.last != session else { return } // Another download told already.
        let count = (lost?.count ?? 0) + 1
        lostSessions[deviceId] = (count, session)
        guard count >= 2 else { return }
        lostSessions[deviceId] = nil
        for download in downloads where download.deviceId == deviceId && (download.state == .waiting || download.state.isRunning) {
            download.state = .failed(.disconnected)
        }
    }

    private func tick() {
        for deviceId in silentTicks.keys { silentTicks[deviceId, default: 0] += 1 }
        for download in downloads where tasks[download.id] != nil {
            // Listing a folder has its own time limit.
            if download.refresh() || download.state == .preparing {
                silentTicks[download.deviceId] = 0
                lostSessions[download.deviceId] = nil
            }
        }
        for download in downloads where download.state.isRunning && tasks[download.id] != nil {
            guard silentTicks[download.deviceId, default: 0] > maxSilentTicks else { continue }
            download.state = .failed(.timedOut)
            tasks[download.id]?.cancel()
        }
    }
}
