import Foundation
import Observation
import OrbynxProtocol

/// What downloads need from the connected phones.
struct DownloadSource {
    /// The devices that can be asked now, each with its session. Observed.
    var sessions: () -> [String: UUID]
    var list: (_ deviceId: String, _ path: String, PageRequest) async throws(FileListError) -> Page<FileEntry>
    var fetch: (_ deviceId: String, _ path: String, _ offset: Int64, any FileReceiver) async throws(FileTransferError) -> Void
}

/// One file or folder that the user downloads. A folder is one download too,
/// with everything in it.
///
/// It keeps what has arrived, so it can go on after a pause or a lost
/// connection. `DownloadManager` decides when it runs.
@Observable
final class Download: Identifiable {
    enum State: Equatable {
        /// For its turn, or for the phone.
        case waiting
        /// Looks what is in the folder.
        case preparing
        case loading
        case paused
        case finished
        case cancelled
        case failed(FileTransferError)

        var isRunning: Bool { self == .preparing || self == .loading }
        /// The user may still expect it to finish.
        var isOpen: Bool { isRunning || self == .waiting || self == .paused }
    }

    /// One file, and where it goes.
    private struct Item {
        /// On the phone, from the top of its storage.
        let path: String
        /// In the download. Empty if the download is this file.
        let localPath: String
        /// As far as is known.
        var size: Int64
    }

    /// More would hardly be on purpose, and all of them are kept in memory.
    static let maxFiles = 100_000
    /// Files of one folder that are asked for at once, so that small ones
    /// don't wait for the network each time.
    private static let requestsAtOnce = 4

    let id = UUID()
    let deviceId: String
    let deviceName: String
    /// The file or folder on the phone.
    let entry: FileEntry
    let addedAt: Date
    private let path: [String]
    private let folder: URL
    private let createsFolder: Bool

    var state = State.waiting
    private(set) var received: Int64 = 0
    /// `nil` while the content of a folder is not known.
    private(set) var total: Int64?
    /// Bytes per second. `nil` until it can be told.
    private(set) var speed: Double?
    private(set) var filesDone = 0
    private(set) var fileCount = 1
    /// Files of a folder that could not be read.
    private(set) var skipped = 0
    /// Where it is now, once it is finished.
    private(set) var saved: SavedItem?

    @ObservationIgnored private var partial: PartialItem?
    /// `nil` until the folder was looked through.
    @ObservationIgnored private var items: [Item]?
    /// The next one to ask for.
    @ObservationIgnored private var remaining: [Int] = []
    @ObservationIgnored private var parts: [Int: FilePart] = [:]
    @ObservationIgnored private var writers: [Int: FileWriter] = [:]
    @ObservationIgnored private var finishedBytes: Int64 = 0
    @ObservationIgnored private var samples: [(time: ContinuousClock.Instant, bytes: Int64)] = []

    init(entry: FileEntry, in path: [String], of device: LinkedDevice, to location: DownloadLocation, at date: Date = .now) {
        self.entry = entry
        self.path = path + [entry.name]
        (deviceId, deviceName) = (device.id, device.name)
        (folder, createsFolder) = (location.folder, location.isDefault)
        addedAt = date
        total = entry.isFolder ? nil : entry.sizeOrNil
    }

    /// From 0 to 1. `nil` if it can't be told.
    var progress: Double? {
        if state == .finished { return 1 }
        guard let total, total > 0 else { return nil }
        return min(1, Double(received) / Double(total))
    }

    var secondsLeft: Double? {
        guard state == .loading, let total, let speed, speed > 0 else { return nil }
        return Double(max(0, total - received)) / speed
    }

    // MARK: - Running

    /// Downloads what is missing. Cancel the task to stop it. Never call it
    /// again before it returned.
    func run(from source: DownloadSource) async throws(FileTransferError) {
        do {
            samples = []
            defer { speed = nil }
            let partial = if let partial { partial } else {
                try await PartialItem.create(entry.name, isFolder: entry.isFolder, in: folder, createsFolder: createsFolder)
            }
            self.partial = partial
            // Otherwise it would undo what the user just chose.
            try Task.checkCancellation()
            if items == nil {
                if entry.isFolder { state = .preparing }
                let items = try await plan(partial, from: source)
                self.items = items
                remaining = Array(items.indices)
                fileCount = items.count
            }
            try Task.checkCancellation()
            state = .loading
            refresh()
            try await loadRemaining(partial, from: source)
            // A folder without one readable file is no success.
            if skipped > 0, filesDone == 0 { throw FileTransferError.unreadable }
            saved = try await partial.finish()
            self.partial = nil
            refresh()
        } catch {
            refresh()
            throw FileTransferError(error)
        }
    }

    /// Everything in the folder, and its folders on this Mac.
    private func plan(_ partial: PartialItem, from source: DownloadSource) async throws -> [Item] {
        guard entry.isFolder else { return [Item(path: path.joined(separator: "/"), localPath: "", size: entry.size)] }
        var items: [Item] = []
        var folders = [(path: path.joined(separator: "/"), localPath: "")]
        // This Mac takes "A" and "a" for the same name, and Android doesn't.
        var taken: Set<String> = []
        func freeName(for name: String, in folder: String) -> String {
            let name = LocalName.safe(name)
            let names = (1...).lazy.map { folder + LocalName.numbered(name, $0) }
            return names.first { taken.insert($0.precomposedStringWithCanonicalMapping.lowercased()).inserted }!
        }
        skipped = 0
        while let (folder, localFolder) = folders.popLast() {
            var cursor: String?
            repeat {
                let page: Page<FileEntry>
                do {
                    page = try await source.list(deviceId, folder, PageRequest(limit: PageRequest.maxLimit, cursor: cursor))
                } catch where folder != path.joined(separator: "/") && (error == .notFound || error == .unreadable) {
                    skipped += 1
                    break
                }
                try Task.checkCancellation()
                for entry in page.items {
                    let path = folder + "/" + entry.name
                    let localPath = freeName(for: entry.name, in: localFolder)
                    if entry.isFolder {
                        try FileManager.default.createDirectory(at: partial.url.appending(path: localPath), withIntermediateDirectories: true)
                        folders.append((path, localPath + "/"))
                    } else {
                        items.append(Item(path: path, localPath: localPath, size: entry.size))
                    }
                }
                guard items.count + folders.count <= Self.maxFiles else {
                    throw FileTransferError.notSaved("It has more than \(Self.maxFiles.formatted()) files")
                }
                cursor = page.next
            } while cursor != nil
        }
        return items
    }

    private func loadRemaining(_ partial: PartialItem, from source: DownloadSource) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            var running = 0
            while true {
                while running < Self.requestsAtOnce, let index = remaining.first {
                    remaining.removeFirst()
                    running += 1
                    group.addTask { @MainActor in try await self.load(index, into: partial, from: source) }
                }
                guard running > 0 else { return }
                try await group.next()
                running -= 1
            }
        }
    }

    /// One file. If it can't be read, a folder goes on without it.
    private func load(_ index: Int, into partial: PartialItem, from source: DownloadSource) async throws {
        guard let item = items?[index] else { return }
        do {
            let url = item.localPath.isEmpty ? partial.url : partial.url.appending(path: item.localPath, directoryHint: .notDirectory)
            do {
                try await load(index, item, to: url, from: source)
            } catch FileTransferError.changed {
                // Once more, from the start.
                parts[index] = nil
                try await load(index, item, to: url, from: source)
            }
            filesDone += 1
        } catch let error as FileTransferError where entry.isFolder && [.notFound, .unreadable, .changed].contains(error) {
            if !item.localPath.isEmpty { try? FileManager.default.removeItem(at: partial.url.appending(path: item.localPath)) }
            parts[index] = nil
            items?[index].size = 0
            skipped += 1
        } catch {
            remaining.insert(index, at: 0) // For the next run.
            throw error
        }
    }

    private func load(_ index: Int, _ item: Item, to url: URL, from source: DownloadSource) async throws {
        let part = parts.removeValue(forKey: index) ?? FilePart()
        let writer = try await FileWriter.open(url, after: part)
        writers[index] = writer
        var failure: FileTransferError?
        do {
            try await source.fetch(deviceId, item.path, part.received, writer)
        } catch {
            failure = error
        }
        let loaded = await writer.close()
        writers[index] = nil
        if let failure {
            parts[index] = loaded
            throw failure
        }
        items?[index].size = loaded.received
        finishedBytes += loaded.received
        if let modified = loaded.modified {
            let date = Date(timeIntervalSince1970: TimeInterval(modified))
            try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path(percentEncoded: false))
        }
    }

    // MARK: - Progress

    /// Reads how far it is. Not after each part, which would draw the list
    /// hundreds of times each second.
    /// - Returns: whether anything arrived since the last time.
    @discardableResult
    func refresh(now: ContinuousClock.Instant = .now) -> Bool {
        for (index, writer) in writers { if let size = writer.size { items?[index].size = size } }
        let bytes = finishedBytes + writers.values.reduce(0) { $0 + $1.received } + parts.values.reduce(0) { $0 + $1.received }
        let done = (bytes, filesDone + skipped)
        defer { lastDone = done }
        if received != bytes { received = bytes }
        if let items {
            // The phone's numbers can be anything.
            let size = items.reduce(Int64(0)) { $0.addingReportingOverflow($1.size).overflow ? .max : $0 + $1.size }
            if total != size { total = size }
        }
        guard state == .loading else { return done != lastDone }
        samples.append((now, bytes))
        // At least two, however long ago.
        while samples.count > 2, samples[1].time.duration(to: now) > .seconds(3) { samples.removeFirst() }
        let time = samples[0].time.duration(to: now).timeInterval
        if time >= 0.5 { speed = max(0, Double(bytes - samples[0].bytes) / time) }
        return done != lastDone
    }

    @ObservationIgnored private var lastDone: (Int64, Int) = (0, 0)

    /// Deletes what has arrived, unless it is finished. It can start over.
    func discard() {
        guard saved == nil else { return }
        let partial = partial
        self.partial = nil
        items = nil
        (parts, remaining, finishedBytes, filesDone, fileCount, skipped) = ([:], [], 0, 0, 1, 0)
        total = entry.isFolder ? nil : entry.sizeOrNil
        received = 0
        // A folder can have thousands of files.
        Task.detached { partial?.discard() }
    }

    /// For the end of the app: before this returns, nothing is left.
    func discardNow() { partial?.discard() }
}
