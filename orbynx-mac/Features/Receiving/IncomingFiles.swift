import Foundation
import Observation
import OrbynxProtocol

/// What receiving needs from the connected phones.
struct IncomingSource {
    var fetch: (_ deviceId: String, _ offer: Int64, _ number: Int32, _ offset: Int64, any FileReceiver) async throws(FileTransferError) -> Void
    /// Tells the phone how its offer ended. Does nothing while it is away.
    var end: (_ deviceId: String, OfferEnded) -> Void
}

/// Files that a phone sends to this Mac together. This Mac asks for one after
/// the other, and keeps what has arrived, so it goes on after a lost connection.
///
/// `ReceivedFiles` decides when it runs.
@Observable
final class IncomingFiles: Identifiable {
    enum State: Equatable {
        /// For the phone, which offers them again when it is back.
        case waiting
        case loading
        /// The phone couldn't read the skipped ones.
        case finished(skipped: Int)
        /// This Mac's user stopped it.
        case stopped
        case failed(Failure)

        var isOver: Bool { self != .waiting && self != .loading }
    }

    enum Failure: Equatable {
        /// The phone's user stopped it.
        case withdrawn
        case noSpace
        /// This Mac could not save them, with the reason.
        case notSaved(String)
        /// The phone couldn't read any of them.
        case unreadable
        /// The phone is connected but sent nothing for a long time.
        case timedOut
    }

    private struct Part {
        let item: PartialItem
        let progress: FilePart
    }

    /// Files that are asked for at once, so that small ones don't wait for the
    /// network each time. Less than `FileDownloadRequest.maxOpen`.
    private static let requestsAtOnce = 4
    /// Of the saved ones, the first that Finder selects.
    private static let maxSelected = 100
    private static let tickInterval = Duration.milliseconds(200)

    let id = UUID()
    let offerId: Int64
    let deviceId: String
    let deviceName: String
    /// The name of the first file, safe to show.
    let firstName: String
    let count: Int
    private let folder: URL
    private let createsFolder: Bool
    private let maxSilentTicks: Int
    private let freeSpace: (URL) -> Int64?

    private(set) var state = State.waiting
    private(set) var received: Int64 = 0
    /// As far as is known.
    private(set) var total: Int64
    /// Bytes per second. `nil` until it can be told.
    private(set) var speed: Double?
    private(set) var filesDone = 0
    private(set) var skipped = 0
    /// Where the first ones are now.
    private(set) var saved: [SavedItem] = []

    @ObservationIgnored private var remaining: [Int32]
    @ObservationIgnored private var parts: [Int32: Part] = [:]
    /// Of those that are loaded now.
    @ObservationIgnored private var writers: [Int32: FileWriter] = [:]
    @ObservationIgnored private var loading: [Int32: PartialItem] = [:]
    @ObservationIgnored private var finishedBytes: Int64 = 0
    @ObservationIgnored private var samples: [(time: ContinuousClock.Instant, bytes: Int64)] = []
    @ObservationIgnored private var isSilent = false
    @ObservationIgnored private var task: Task<Void, Never>?

    init(
        _ offer: FileOffer, from device: LinkedDevice, to location: DownloadLocation, patience: Duration = .seconds(30),
        freeSpace: @escaping (URL) -> Int64? = IncomingFiles.freeSpace
    ) {
        offerId = offer.id
        (deviceId, deviceName) = (device.id, device.name)
        firstName = FileEntry(name: offer.title, kind: .file, modified: 0).displayName
        count = Int(offer.files)
        total = offer.size
        remaining = Array(1...max(1, offer.files))
        (folder, createsFolder) = (location.folder, location.isDefault)
        maxSilentTicks = Int(patience / Self.tickInterval)
        self.freeSpace = freeSpace
    }

    /// From 0 to 1. `nil` if it can't be told.
    var progress: Double? {
        if case .finished = state { return 1 }
        return total > 0 ? min(1, Double(received) / Double(total)) : nil
    }

    var secondsLeft: Double? {
        guard state == .loading, let speed, speed > 0 else { return nil }
        return Double(max(0, total - received)) / speed
    }

    // MARK: - Running

    /// Loads what is missing, once an earlier attempt has ended.
    /// - Parameter onEnd: called when it is over, unless `stop` was called.
    func start(from source: IncomingSource, onEnd: @escaping (OfferEnded) -> Void) {
        let earlier = task
        task = Task {
            await earlier?.value
            guard !state.isOver, let end = await run(from: source) else { return }
            onEnd(end)
        }
    }

    /// Loads nothing more and deletes what isn't complete. Does nothing if it is over.
    func stop(as state: State = .stopped) {
        guard !self.state.isOver else { return }
        self.state = state
        task?.cancel()
        // Otherwise a part that is being written would come back.
        task = Task { [task] in
            await task?.value
            discard()
        }
    }

    /// For the end of the app: before this returns, no unfinished file is left.
    func discardNow() {
        for item in parts.values.map(\.item) + loading.values { item.discard() }
    }

    private func discard() {
        parts = [:]
        remaining = []
    }

    /// - Returns: what to tell the phone. `nil` if it isn't over, or somebody else ended it.
    private func run(from source: IncomingSource) async -> OfferEnded? {
        state = .loading
        (samples, isSilent) = ([], false)
        // The Mac must not sleep meanwhile.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Receiving files from a phone")
        let work = Task { try await loadRemaining(from: source) }
        let ticker = Task {
            var ticks = 0
            while !Task.isCancelled {
                ticks = refresh() ? 0 : ticks + 1
                if ticks >= maxSilentTicks {
                    isSilent = true
                    work.cancel()
                }
                try? await Task.sleep(for: Self.tickInterval)
            }
        }
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            ticker.cancel()
            speed = nil
        }
        var failure: FileTransferError?
        do {
            if isFull { throw FileTransferError.notSaved("") }
            try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
        } catch {
            failure = FileTransferError(error)
        }
        refresh()
        // `stop` was called meanwhile.
        guard !state.isOver else { return nil }
        switch failure {
        case nil:
            // The phone's user should know that nothing arrived.
            state = skipped == count ? .failed(.unreadable) : .finished(skipped: skipped)
            return OfferEnded(id: offerId, reason: .complete, skipped: Int32(skipped))
        case .offline, .disconnected:
            state = .waiting
            return nil
        case .cancelled where !isSilent:
            state = .waiting
            return nil
        case .notSaved(let reason):
            let isFull = isFull
            state = .failed(isFull ? .noSpace : .notSaved(reason))
            discard()
            return OfferEnded(id: offerId, reason: isFull ? .noSpace : .failed)
        default:
            state = .failed(.timedOut)
            discard()
            return OfferEnded(id: offerId, reason: .failed)
        }
    }

    private var isFull: Bool { freeSpace(folder).map { $0 < total - received } ?? false }

    private func loadRemaining(from source: IncomingSource) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            var running = 0
            while true {
                try Task.checkCancellation()
                while running < Self.requestsAtOnce, let number = remaining.first {
                    remaining.removeFirst()
                    running += 1
                    group.addTask { @MainActor in try await self.load(number, from: source) }
                }
                guard running > 0 else { return }
                try await group.next()
                running -= 1
            }
        }
    }

    /// One file. The others go on without it if the phone can't read it.
    private func load(_ number: Int32, from source: IncomingSource) async throws {
        do {
            do {
                try await loadOnce(number, from: source)
            } catch FileTransferError.changed {
                // Once more, from the start.
                parts[number] = nil
                try await loadOnce(number, from: source)
            }
            filesDone += 1
        } catch let error as FileTransferError where [.notFound, .unreadable, .changed, .noAccess].contains(error) {
            parts[number] = nil
            skipped += 1
        } catch {
            remaining.insert(number, at: 0) // For the next attempt.
            throw error
        }
    }

    private func loadOnce(_ number: Int32, from source: IncomingSource) async throws {
        let part = parts.removeValue(forKey: number)
        // Only the phone knows the name, and says it with the first bytes.
        let item = if let part { part.item } else {
            try await PartialItem.create("From \(deviceName)", isFolder: false, in: folder, createsFolder: createsFolder)
        }
        loading[number] = item
        defer { loading[number] = nil }
        let writer = try await FileWriter.open(item.url, after: part?.progress ?? FilePart())
        writers[number] = writer
        var failure: FileTransferError?
        do {
            try await source.fetch(deviceId, offerId, number, part?.progress.received ?? 0, writer)
        } catch {
            failure = error
        }
        let loaded = await writer.close()
        writers[number] = nil
        if let failure {
            parts[number] = Part(item: item, progress: loaded)
            throw failure
        }
        if let modified = loaded.modified {
            let date = Date(timeIntervalSince1970: TimeInterval(modified))
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: item.url.path(percentEncoded: false))
        }
        let file = try await item.finish(as: writer.path.split(separator: "/").map(String.init))
        finishedBytes += loaded.received
        if saved.count < Self.maxSelected { saved.append(file) }
    }

    /// Reads how far it is. Not after each part, which would draw the list
    /// hundreds of times each second.
    /// - Returns: whether anything arrived since the last time.
    @discardableResult
    private func refresh(now: ContinuousClock.Instant = .now) -> Bool {
        let bytes = finishedBytes + writers.values.reduce(0) { $0 + $1.received } + parts.values.reduce(0) { $0 + $1.progress.received }
        let done = (bytes, filesDone + skipped)
        defer { lastDone = done }
        if received != bytes { received = bytes }
        // A file can have grown since it was offered.
        if total < bytes { total = bytes }
        guard state == .loading else { return done != lastDone }
        samples.append((now, bytes))
        while samples.count > 2, samples[1].time.duration(to: now) > .seconds(3) { samples.removeFirst() }
        let time = samples[0].time.duration(to: now).timeInterval
        if time >= 0.5 { speed = max(0, Double(bytes - samples[0].bytes) / time) }
        return done != lastDone
    }

    @ObservationIgnored private var lastDone: (Int64, Int) = (0, 0)

    /// On the disk of `folder`, which may not exist yet. `nil` if it can't be told.
    nonisolated static func freeSpace(at folder: URL) -> Int64? {
        var folder = folder
        while !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)), folder.pathComponents.count > 1 {
            folder.deleteLastPathComponent()
        }
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        // 0 on disks that don't know the first one, such as USB sticks.
        if let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 { return free }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }
}
