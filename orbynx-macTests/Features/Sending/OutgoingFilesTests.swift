import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// Which files are sent, and how they are read, with real folders.
@Suite("OutgoingFiles")
final class OutgoingFilesTests {
    private let folder = URL.temporaryDirectory.appending(path: "outgoing-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    @discardableResult
    private func write(_ path: String, _ content: String = "x") throws -> URL {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url)
        return url
    }

    private func find(_ names: String...) async throws -> OutgoingFiles {
        try await .find(in: names.compactMap { BoxFile(url: folder.appending(path: $0)) })
    }

    private func read(_ files: OutgoingFiles, _ number: Int32, from offset: Int64 = 0, stopAfter limit: Int = .max) async -> [PeerMessage.Content] {
        var messages: [PeerMessage.Content] = []
        await files.offered(as: 7, title: "t").read(.init(id: 5, offer: 7, number: number, offset: offset)) { message in
            guard messages.count < limit else { return false }
            messages.append(message)
            return true
        }
        return messages
    }

    @Test func foldersAreSentWithTheirFoldersButWithoutHiddenFilesAndLinks() async throws {
        try write("Trip/b.jpg", "12345")
        try write("Trip/day 2/a.jpg", "12")
        try write("Trip/.DS_Store")
        try FileManager.default.createDirectory(at: folder.appending(path: "Trip/empty"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "Trip/link"), withDestinationURL: URL(filePath: "/etc/hosts"))
        try write("note.txt", "123")
        let files = try await find("note.txt", "Trip")
        #expect(files.items.map(\.path) == ["note.txt", "Trip/b.jpg", "Trip/day 2/a.jpg"])
        #expect(files.progress == .init(total: 10))
        let offer = files.offered(as: 7, title: "note.txt").offer
        #expect(offer.id == 7 && offer.files == 3 && offer.size == 10 && offer.title == "note.txt")
    }

    @Test func filesWithTheSameNameGetANumber() async throws {
        try write("a/IMG.jpg")
        try write("b/img.jpg")
        let files = try await find("a/IMG.jpg", "b/img.jpg")
        #expect(files.items.map(\.path) == ["IMG.jpg", "img 2.jpg"])
    }

    @Test func foldersWithoutFilesAreNothing() async throws {
        try write("Trip/.hidden")
        await #expect(throws: OutgoingFiles.Failure.empty) { try await self.find("Trip") }
    }

    @Test func namesAreWrittenAsOtherSystemsDo() async throws {
        try write("cafe\u{301}.txt")
        #expect(try await find("cafe\u{301}.txt").items[0].path.utf8.elementsEqual("café.txt".precomposedStringWithCanonicalMapping.utf8))
    }

    @Test func aTitleFitsInTheMessage() {
        let title = FileOffer(id: 1, files: 1, size: 1, title: String(repeating: "👩‍💻", count: 100)).title
        #expect(title.utf8.count <= 255 && title.utf8.count > 240 && title.last == "👩‍💻")
    }

    @Test func readsAFileAndCountsIt() async throws {
        try write("a.txt", "hello")
        try write("b.pdf", "world!")
        let files = try await find("a.txt", "b.pdf")
        #expect(!files.progress.isAccepted)
        let messages = await read(files, 2, from: 2)
        guard case .fileStart(let start) = messages.first else { return #expect(Bool(false)) }
        #expect(start.path == "b.pdf" && start.type == "application/pdf" && start.size == 6 && start.modified > 1_700_000_000)
        #expect(messages.dropFirst() == [.fileData(.init(id: 5, content: Data("rld!".utf8))), .fileEnd(.init(id: 5))])
        #expect(files.progress == .init(sent: 6, total: 11, filesDone: 1, isAccepted: true), "with what the phone had already")
        _ = await read(files, 1)
        #expect(files.progress == .init(sent: 11, total: 11, filesDone: 2, isAccepted: true))
        // The phone asks again, such as after a restart.
        _ = await read(files, 1, stopAfter: 1)
        #expect(files.progress == .init(sent: 6, total: 11, filesDone: 1, isAccepted: true))
    }

    @Test func aFileCanChangeUntilItIsAskedFor() async throws {
        try write("a.txt", "hello")
        let files = try await find("a.txt")
        try write("a.txt", "hello world")
        #expect(await read(files, 1).last == .fileEnd(.init(id: 5)))
        #expect(files.progress == .init(sent: 11, total: 11, filesDone: 1, isAccepted: true))
    }

    /// Any offset can come from the network.
    @Test(arguments: [6, Int64.max]) func refusesAnOffsetBehindTheEnd(offset: Int64) async throws {
        try write("a.txt", "hello")
        let files = try await find("a.txt")
        #expect(await read(files, 1, from: offset) == [.downloadFailed(.init(id: 5, reason: .changed))])
        #expect(files.progress.sent == 0 && files.progress.filesDone == 0)
    }

    @Test func aFileThatIsGoneIsSaidToBe() async throws {
        let url = try write("a.txt")
        let files = try await find("a.txt")
        try FileManager.default.removeItem(at: url)
        #expect(await read(files, 1) == [.downloadFailed(.init(id: 5, reason: .notFound))])
    }

    @Test func aTemporaryCopyIsDeletedWithTheLastFile() async throws {
        var copy: TemporaryCopy? = try TemporaryCopy()
        let url = copy!.folder.appending(path: "photo.jpg")
        try Data([1]).write(to: url)
        var files = await BoxFile.read([url], copy: copy)
        copy = nil
        #expect(files.count == 1 && FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        files = []
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }
}
