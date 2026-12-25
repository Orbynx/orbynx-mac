import Foundation
import Observation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// The test plays the phone: it decides what arrives, and when.
///
/// One after the other: together they would keep the main thread so busy that
/// other suites run into their time limits.
@Suite("DownloadManager", .serialized, .timeLimit(.minutes(1)))
final class DownloadManagerTests {
    @Observable final class Connection {
        var ids: Set<String> = ["phone"] { didSet { session = UUID() } }
        private(set) var session = UUID()
    }

    private struct Request: Equatable {
        let path: String
        let offset: Int64
    }

    private let folder = URL.temporaryDirectory.appending(path: "downloads-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let suite = "DownloadManagerTests-\(UUID().uuidString)"
    private let location: DownloadLocation
    private let connection = Connection()
    private let device = LinkedDevice(
        id: "phone", name: "Pixel", model: "Google Pixel", platform: "Android 17", kind: .phone, fingerprint: "ab",
        pairedAt: .now, lastConnectedAt: nil, status: .connected
    )

    private var files: [String: Data] = [:]
    private var folders: [String: [FileEntry]] = [:]
    private var modified: Int64 = 1_700_000_000
    /// Files stop after this many bytes, until it is `nil`.
    private var limit: Int?
    /// Instead of the content.
    private var failures: [String: FileTransferError] = [:]
    /// Whether a download notices at once that the phone is gone. If not, it
    /// ends when this is `true` again.
    private var noticesLoss = true
    private var requests: [Request] = []
    private var atOnce = 0
    private var mostAtOnce = 0

    private var opened: [URL] = []
    private var revealed: [URL] = []
    private var canOpen = true
    private lazy var manager = DownloadManager(
        openFile: { [unowned self] in opened.append($0); return canOpen },
        showInFinder: { [unowned self] in revealed.append($0) }
    )
    private var run: Task<Void, Never>?

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        location = DownloadLocation(defaults: UserDefaults(suiteName: suite)!)
        try location.choose(folder)
        connect()
    }

    private func connect() {
        run?.cancel()
        run = Task { [manager, connection] in
            await manager.run(from: DownloadSource(
                sessions: { Dictionary(uniqueKeysWithValues: connection.ids.map { ($0, connection.session) }) },
                list: { [unowned self] _, path, page throws(FileListError) in
                    guard let entries = folders[path] else { throw .unreadable }
                    let start = Int(page.cursor) ?? 0, end = min(entries.count, start + 2)
                    return Page(items: Array(entries[start..<end]), next: end < entries.count ? "\(end)" : nil, total: entries.count)
                },
                fetch: { [unowned self] _, path, offset, receiver throws(FileTransferError) in try await send(path, offset, receiver) }
            ))
        }
    }

    deinit {
        run?.cancel()
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    private func send(_ path: String, _ offset: Int64, _ receiver: any FileReceiver) async throws(FileTransferError) {
        requests.append(.init(path: path, offset: offset))
        atOnce += 1
        mostAtOnce = max(mostAtOnce, atOnce)
        defer { atOnce -= 1 }
        guard connection.ids.contains("phone") else { throw .offline }
        let session = connection.session
        if let failure = failures[path] { throw failure }
        guard let data = files[path] else { throw .notFound }
        try receiver.start(.init(id: 1, size: Int64(data.count), modified: modified))
        var position = Int(offset)
        while position < data.count {
            if Task.isCancelled { throw .cancelled }
            if session != connection.session, noticesLoss { throw .disconnected }
            if let limit, position >= limit {
                try? await Task.sleep(for: .milliseconds(2))
                continue
            }
            let end = min(data.count, position + 10, limit ?? .max)
            try receiver.write(data[position..<end])
            position = end
        }
    }

    private nonisolated static func file(_ name: String, _ size: Int64 = 100) -> FileEntry { .init(name: name, kind: .file, modified: 1, size: size) }
    private nonisolated static func folder(_ name: String) -> FileEntry { .init(name: name, kind: .folder, modified: 1) }
    private nonisolated static func bytes(_ count: Int = 100) -> Data { Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }

    @discardableResult
    private func start(_ entries: FileEntry..., in path: [String] = []) -> Download {
        manager.start(entries, in: path, of: device, to: location)
        return manager.downloads[0]
    }

    private func reaches(_ state: Download.State, _ download: Download, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        do {
            try await eventually("\(state)", sourceLocation: sourceLocation) { download.state == state }
        } catch {
            Issue.record("It is \(download.state)", sourceLocation: sourceLocation)
            throw error
        }
    }

    private var saved: [String] {
        FileManager.default.subpaths(atPath: folder.path)?.sorted() ?? []
    }

    // MARK: - Files

    @Test func aFileIsSavedInTheChosenFolder() async throws {
        files["DCIM/a.jpg"] = Self.bytes(12_345)
        let download = start(Self.file("a.jpg", 1), in: ["DCIM"])
        try await reaches(.finished, download)
        let url = folder.appending(path: "a.jpg")
        #expect(saved == ["a.jpg"])
        #expect(try Data(contentsOf: url) == files["DCIM/a.jpg"])
        #expect(try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == Date(timeIntervalSince1970: 1_700_000_000))
        #expect((download.received, download.total, download.progress) == (12_345, 12_345, 1))
        #expect(!manager.isActive && manager.progress == nil)

        manager.open(download)
        manager.reveal(download)
        #expect(opened.map(\.lastPathComponent) == ["a.jpg"] && revealed.map(\.lastPathComponent) == ["a.jpg"])
        canOpen = false
        #expect(manager.open(download))
        #expect(revealed.count == 2, "no app opens it, so it is shown")
        try FileManager.default.removeItem(at: url)
        #expect(!manager.open(download) && !manager.reveal(download))
    }

    @Test func anEmptyFileIsSavedToo() async throws {
        files["a"] = Data()
        try await reaches(.finished, start(Self.file("a", 0)))
        #expect(saved == ["a"])
    }

    @Test func manyRunAFewAtATimeInOrder() async throws {
        let names = (0..<40).map { "\($0)" }
        for name in names { files[name] = Self.bytes(30) }
        limit = 10
        manager.start(names.map { Self.file($0, 30) }, in: [], of: device, to: location)
        try await eventually("the first ones") { atOnce == 3 }
        #expect(Set(requests.map(\.path)) == ["0", "1", "2"])
        limit = nil
        try await eventually("all") { manager.downloads.allSatisfy { $0.state == .finished } }
        #expect(mostAtOnce == 3)
        #expect(Set(requests.map(\.path)) == Set(names) && requests.count == 40)
        // Those that run together make their files at the same time.
        for (index, request) in requests.enumerated() { #expect(abs(Int(request.path)! - index) < 3) }
        #expect(saved == names.sorted())
    }

    @Test func pausingKeepsWhatArrived() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        try await eventually("part of it") { download.received == 40 }
        #expect(download.progress == 0.4 && manager.progress != nil)
        manager.pause(download)
        try await eventually("stopped") { atOnce == 0 }
        #expect(download.state == .paused && saved == ["a.orbynxdownload"])
        limit = nil
        manager.resume(download)
        try await reaches(.finished, download)
        #expect(requests == [.init(path: "a", offset: 0), .init(path: "a", offset: 40)])
        #expect(try Data(contentsOf: folder.appending(path: "a")) == files["a"])
    }

    /// The user is faster than the disk.
    @Test func pausingAndResumingAtOnce() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        for _ in 1...20 {
            manager.pause(download)
            await Task.yield()
            manager.resume(download)
            await Task.yield()
        }
        limit = nil
        try await reaches(.finished, download)
        #expect(try Data(contentsOf: folder.appending(path: "a")) == files["a"])
        #expect(saved == ["a"] && mostAtOnce == 1)
    }

    @Test func cancellingDeletesWhatArrived() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        try await eventually("part of it") { download.received == 40 }
        manager.cancel(download)
        try await eventually("deleted") { saved.isEmpty }
        #expect(download.state == .cancelled && !manager.isActive)

        limit = nil
        manager.resume(download)
        try await reaches(.finished, download)
        #expect(requests.last?.offset == 0 && saved == ["a"])
    }

    @Test func cancellingAPausedOneDeletesItToo() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        try await eventually("part of it") { download.received == 40 }
        manager.pause(download)
        try await eventually("stopped") { atOnce == 0 }
        manager.remove(download)
        try await eventually("deleted") { saved.isEmpty }
        #expect(manager.downloads.isEmpty)
    }

    @Test func clearingKeepsTheFilesAndWhatIsNotOver() async throws {
        (files["a"], files["b"]) = (Self.bytes(), Self.bytes())
        let done = start(Self.file("a"))
        try await reaches(.finished, done)
        limit = 0
        let open = start(Self.file("b"))
        #expect(manager.canClear)
        manager.clear()
        #expect(manager.downloads.map(\.id) == [open.id] && saved.contains("a"))
        #expect(!manager.canClear)
        manager.keep(only: ["phone"])
        #expect(manager.downloads.count == 1)
        manager.keep(only: [])
        #expect(manager.downloads.isEmpty)
        try await eventually("its part is gone") { saved == ["a"] }
    }

    // MARK: - Trouble

    @Test func aLostConnectionGoesOnByItself() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        // More often than an old phone app may.
        for round in 1...4 {
            limit = round * 20
            try await eventually("part of it") { download.received == round * 20 }
            connection.ids = []
            try await reaches(.waiting, download)
            connection.ids = ["phone"]
            try await eventually("asked again") { requests.count == round + 1 }
        }
        limit = nil
        try await reaches(.finished, download)
        #expect(requests.map(\.offset) == [0, 20, 40, 60, 80])
        #expect(try Data(contentsOf: folder.appending(path: "a")) == files["a"])
    }

    @Test func startsOnceThePhoneConnects() async throws {
        connection.ids = []
        try await Task.sleep(for: .milliseconds(20))
        files["a"] = Self.bytes()
        let download = start(Self.file("a"))
        try await Task.sleep(for: .milliseconds(50))
        #expect(download.state == .waiting && requests.isEmpty && saved.isEmpty)
        connection.ids = ["phone"]
        try await reaches(.finished, download)
    }

    /// It ends the session when it is asked. That must not go on forever.
    @Test func anOldPhoneAppIsNotAskedAgainAndAgain() async throws {
        for name in ["a", "b", "c", "d", "e"] {
            failures[name] = .disconnected
            manager.start([Self.file(name)], in: [], of: device, to: location)
        }
        for round in 1...3 {
            // Not in the third round.
            try await eventually("asked") { requests.count == 3 * min(round, 2) && !manager.downloads.contains { $0.state.isRunning } }
            connection.ids = []
            try await Task.sleep(for: .milliseconds(50))
            connection.ids = ["phone"]
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(manager.downloads.allSatisfy { $0.state == .failed(.disconnected) })
        #expect(requests.count == 6)
    }

    /// The phone can be back before the download has noticed that it was gone.
    @Test func aConnectionThatIsBackAtOnceIsUsed() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        try await eventually("part of it") { download.received == 40 }
        noticesLoss = false
        connection.ids = []
        try await Task.sleep(for: .milliseconds(50))
        connection.ids = ["phone"]
        try await Task.sleep(for: .milliseconds(50))
        limit = nil
        noticesLoss = true
        try await reaches(.finished, download)
        #expect(requests.map(\.offset) == [0, 40])
    }

    /// The same as above, but the phone is gone before the downloads end.
    @Test func anOldPhoneAppIsNotAskedForeverIfTheDownloadsEndLate() async throws {
        files["a"] = Self.bytes()
        limit = 0
        let download = start(Self.file("a"))
        for round in 1...3 {
            // Not in the third round.
            try await eventually("asked") { requests.count == min(round, 2) }
            noticesLoss = false
            connection.ids = []
            try await Task.sleep(for: .milliseconds(50))
            noticesLoss = true
            try await eventually("ended") { atOnce == 0 && !download.state.isRunning }
            connection.ids = ["phone"]
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(download.state == .failed(.disconnected) && requests.count == 2)
    }

    @Test func aFileThatChangedStartsOver() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        try await eventually("part of it") { download.received == 40 }
        manager.pause(download)
        try await eventually("stopped") { atOnce == 0 }
        files["a"] = Self.bytes(70)
        modified += 1
        limit = nil
        manager.resume(download)
        try await reaches(.finished, download)
        #expect(requests.map(\.offset) == [0, 40, 0] && download.total == 70)
        #expect(try Data(contentsOf: folder.appending(path: "a")) == files["a"])
    }

    @Test func aFailureCanBeTriedAgain() async throws {
        files["a"] = Self.bytes()
        for failure in [FileTransferError.noAccess, .notFound, .changed] {
            failures["a"] = failure
            let download = start(Self.file("a"))
            try await reaches(.failed(failure), download)
            failures = [:]
            manager.resume(download)
            try await reaches(.finished, download)
        }
        #expect(saved == ["a", "a 2", "a 3"])
    }

    @Test func aFolderThatIsGoneIsAnError() async throws {
        files["a"] = Self.bytes()
        try FileManager.default.removeItem(at: folder)
        let download = start(Self.file("a"))
        try await eventually("failed") { if case .failed(.notSaved) = download.state { true } else { false } }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        manager.resume(download)
        try await reaches(.finished, download)
    }

    @Test func aPhoneThatSendsNothingTimesOut() async throws {
        manager = DownloadManager(patience: .milliseconds(900))
        connect()
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        try await reaches(.failed(.timedOut), download)
        limit = nil
        manager.resume(download)
        try await reaches(.finished, download)
        #expect(requests.map(\.offset) == [0, 40])
    }

    @Test func nothingIsLeftWhenTheAppQuits() async throws {
        files["a"] = Self.bytes()
        limit = 40
        let download = start(Self.file("a"))
        try await eventually("part of it") { download.received == 40 }
        manager.discardUnfinished()
        #expect(saved.isEmpty)
    }

    // MARK: - Folders

    private func makeTrips() {
        folders = [
            "DCIM/Trips": [Self.folder("Rome"), Self.folder("Empty"), Self.file("a.jpg"), Self.file("A.jpg"), Self.file("b.jpg")],
            "DCIM/Trips/Rome": [Self.file("a.jpg"), Self.file("\u{E9}"), Self.file("e\u{301}")],
            "DCIM/Trips/Empty": [],
        ]
        for (path, entries) in folders { for entry in entries where !entry.isFolder { files[path + "/" + entry.name] = Self.bytes() } }
    }

    @Test func aFolderIsOneDownloadWithEverythingInIt() async throws {
        makeTrips()
        let download = start(Self.folder("Trips"), in: ["DCIM"])
        try await reaches(.finished, download)
        #expect(manager.downloads.count == 1 && (download.filesDone, download.fileCount, download.total) == (6, 6, 600))
        // This Mac doesn't tell "a" from "A", nor two spellings of "é".
        #expect(saved.filter { !$0.hasPrefix("Trips/Rome/") } == ["Trips", "Trips/A 2.jpg", "Trips/Empty", "Trips/Rome", "Trips/a.jpg", "Trips/b.jpg"])
        #expect(saved.count { $0.hasPrefix("Trips/Rome/") } == 3)
        #expect(try Data(contentsOf: folder.appending(path: "Trips/a.jpg")) == files["DCIM/Trips/a.jpg"])
        #expect(try Data(contentsOf: folder.appending(path: "Trips/A 2.jpg")) == files["DCIM/Trips/A.jpg"])
        #expect(try Data(contentsOf: folder.appending(path: "Trips/Rome/a.jpg")) == files["DCIM/Trips/Rome/a.jpg"])
    }

    @Test func aFolderGoesOnAfterAPause() async throws {
        makeTrips()
        limit = 40
        let download = start(Self.folder("Trips"), in: ["DCIM"])
        try await eventually("parts of four") { download.received == 160 }
        manager.pause(download)
        try await eventually("stopped") { atOnce == 0 }
        #expect(download.state == .paused && download.received == 160)
        limit = nil
        manager.resume(download)
        try await reaches(.finished, download)
        #expect(requests.count { $0.offset == 40 } == 4 && requests.count == 10)
        for (name, path) in [("a.jpg", "DCIM/Trips/a.jpg"), ("Rome/a.jpg", "DCIM/Trips/Rome/a.jpg")] {
            #expect(try Data(contentsOf: folder.appending(path: "Trips/" + name)) == files[path])
        }
    }

    @Test func whatCannotBeReadIsSkippedAndCounted() async throws {
        makeTrips()
        folders["DCIM/Trips/Empty"] = nil
        failures["DCIM/Trips/b.jpg"] = .unreadable
        files["DCIM/Trips/Rome/a.jpg"] = nil
        let download = start(Self.folder("Trips"), in: ["DCIM"])
        try await reaches(.finished, download)
        #expect((download.filesDone, download.skipped) == (4, 3))
        #expect(!saved.contains("Trips/b.jpg") && !saved.contains("Trips/Rome/a.jpg"))
        #expect(download.statusText.contains("3 files couldn't be read"))

        try await reaches(.failed(.unreadable), start(Self.folder("Missing")))
    }

    // MARK: - Words

    @Test func timesAreRoundedUp() {
        #expect(Download.timeText(0) == "1 s left" && Download.timeText(59.2) == "1 min left" && Download.timeText(61) == "2 min left")
        #expect(Download.timeText(3_700) == "1 h 1 min left" && Download.timeText(.infinity) == "a long time left")
    }
}
