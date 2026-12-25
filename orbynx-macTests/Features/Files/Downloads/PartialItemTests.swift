import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("PartialItem")
final class PartialItemTests {
    private let folder = URL.temporaryDirectory.appending(path: "partial-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private var names: [String] { get throws { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() } }

    private func create(_ name: String, isFolder: Bool = false) async throws -> PartialItem {
        try await .create(name, isFolder: isFolder, in: folder, createsFolder: false)
    }

    @Test func neverReplacesAFile() async throws {
        try Data("mine".utf8).write(to: folder.appending(path: "a.tar.jpg"))
        let first = try await create("a.tar.jpg"), second = try await create("a.tar.jpg")
        #expect(try names == ["a.tar 2.jpg.orbynxdownload", "a.tar.jpg", "a.tar.jpg.orbynxdownload"])
        #expect(try await first.finish().url.lastPathComponent == "a.tar 2.jpg")
        #expect(try await second.finish().url.lastPathComponent == "a.tar 3.jpg")
        #expect(try Data(contentsOf: folder.appending(path: "a.tar.jpg")) == Data("mine".utf8))
        #expect(try names.count == 3)
    }

    @Test func aFolderKeepsItsContent() async throws {
        let item = try await create("Trips", isFolder: true)
        try Data("x".utf8).write(to: item.url.appending(path: "a"))
        let saved = try await item.finish()
        #expect(saved.exists && saved.url.lastPathComponent == "Trips")
        #expect(FileManager.default.fileExists(atPath: saved.url.appending(path: "a").path))
    }

    @Test func leavesNothingUnlessFinished() async throws {
        do { _ = try await create("forgotten", isFolder: true) }
        let discarded = try await create("discarded")
        discarded.discard()
        #expect(try names == [])
        let finished = try await create("finished").finish()
        #expect(finished.exists)
    }

    @Test func aMissingFolderIsMadeOnlyIfItIsTheDefault() async throws {
        let missing = folder.appending(path: "a/b", directoryHint: .isDirectory)
        await #expect(throws: POSIXError.self) { try await PartialItem.create("x", isFolder: false, in: missing, createsFolder: false) }
        let item = try await PartialItem.create("x", isFolder: false, in: missing, createsFolder: true)
        #expect(FileManager.default.fileExists(atPath: item.url.path))
    }

    /// The name comes from the phone.
    @Test func namesAreMadeSafe() async throws {
        #expect(LocalName.safe("a b.jpg") == "a b.jpg")
        #expect(LocalName.safe("photo\u{202E}gnp.app") == "photo\u{FFFD}gnp.app")
        #expect(LocalName.safe(".zshrc") == "_zshrc")
        #expect(LocalName.safe("..") == "_.")
        #expect(LocalName.safe("../../a") == "_._.._a")
        for name in [String(repeating: "é", count: 127) + ".jpeg", String(repeating: "👩‍👩‍👧", count: 40), "a." + String(repeating: "b", count: 253)] {
            #expect(LocalName.safe(name).utf8.count <= 231)
            let first = try await create(name), second = try await create(name)
            _ = try await first.finish()
            _ = try await second.finish()
        }
        #expect(LocalName.safe(String(repeating: "é", count: 127) + ".jpeg").hasSuffix("é.jpeg"), "the type stays")
        #expect(LocalName.numbered(".a", 2) == ".a 2" && LocalName.numbered("a", 1) == "a")
    }

    // MARK: - FileWriter

    private func start(_ size: Int64, _ modified: Int64 = 7) -> FileStart { .init(id: 1, size: size, modified: modified) }

    @Test func goesOnWhereItStopped() async throws {
        let url = folder.appending(path: "file")
        let first = try await FileWriter.open(url, after: .init())
        try first.start(start(6))
        try first.write(Data("abc".utf8))
        let part = await first.close()
        #expect(part == .init(received: 3, size: 6, modified: 7))
        try first.write(Data("late".utf8))
        #expect(first.received == 3)

        // More was written than was counted.
        try Data("abcGARBAGE".utf8).write(to: url)
        let second = try await FileWriter.open(url, after: part)
        #expect(second.received == 3)
        try second.start(start(6))
        try second.write(Data("def".utf8))
        #expect(await second.close().received == 6)
        #expect(try Data(contentsOf: url) == Data("abcdef".utf8))
    }

    @Test func partsOfTwoVersionsNeverMix() async throws {
        let url = folder.appending(path: "file")
        try Data("abc".utf8).write(to: url)
        let part = FilePart(received: 3, size: 6, modified: 7)
        for other in [start(5), start(6, 8)] {
            let writer = try await FileWriter.open(url, after: part)
            #expect(throws: FileTransferError.changed) { try writer.start(other) }
            _ = await writer.close()
        }
        try Data("a".utf8).write(to: url)
        await #expect(throws: FileTransferError.changed, "it got shorter on this Mac") { try await FileWriter.open(url, after: part) }
    }
}
