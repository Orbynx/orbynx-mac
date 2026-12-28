import Foundation
import OrbynxProtocol
import Synchronization
import Testing
@testable import orbynx_mac

/// What a phone can see of this Mac, with real folders.
@Suite("MacFiles")
final class MacFilesTests {
    /// Not shared itself, only `shared` in it.
    private let outside = URL.temporaryDirectory.appending(path: "mac-files-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let shared: URL
    private let files: MacFiles

    init() throws {
        shared = outside.appending(path: "shared", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        files = MacFiles { [shared] in [SharedFolder(name: "Work", url: shared)] }
    }

    deinit { try? FileManager.default.removeItem(at: outside) }

    private func write(_ path: String, _ content: String = "x") throws {
        let url = shared.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url)
    }

    private func page(_ path: String, limit: Int = 100, cursor: String? = nil) throws -> Page<FileEntry> {
        guard case .files(let list) = files.list(.init(id: 3, path: path, page: .init(limit: limit, cursor: cursor))) else { throw CocoaError(.fileNoSuchFile) }
        #expect(list.id == 3 && list.isValid)
        return list.page
    }

    private func failure(_ path: String, of files: MacFiles? = nil) -> FileListFailure.Reason? {
        guard case .filesFailed(let failure) = (files ?? self.files).list(.init(id: 3, path: path, page: .init())) else { return nil }
        return failure.reason
    }

    private func read(_ path: String, from offset: Int64 = 0, onMessage: (Int) throws -> Bool = { _ in true }) async -> [PeerMessage.Content] {
        var messages: [PeerMessage.Content] = []
        await files.read(.init(id: 5, path: path, offset: offset)) { message in
            messages.append(message)
            return (try? onMessage(messages.count)) ?? false
        }
        return messages
    }

    private func content(_ messages: [PeerMessage.Content]) -> Data {
        messages.reduce(into: Data()) { if case .fileData(let part) = $1 { $0 += part.content } }
    }

    // MARK: - Folders

    @Test func theTopHasOnlyTheSharedFolders() throws {
        try write("a.txt")
        let top = try page("")
        #expect(top.items.map(\.name) == ["Work"] && top.items[0].isFolder && top.items[0].items == 1)
        let nothing = MacFiles { [] }
        #expect(failure("", of: nothing) == .noAccess && failure("Work", of: nothing) == .noAccess)
    }

    @Test func foldersComeFirstThenFilesByName() throws {
        for name in ["b.pdf", "A.txt", "zoo/one.txt", "zoo/two.txt", "zoo/.hidden", "Attic/x"] { try write(name, "12345") }
        let items = try page("Work").items
        #expect(items.map(\.name) == ["Attic", "zoo", "A.txt", "b.pdf"])
        #expect(items[1].items == 2 && items[1].kind == .folder)
        #expect(items[3].size == 5 && items[3].type == "application/pdf" && items[3].modified > 1_700_000_000)
    }

    @Test func pagesHaveEverythingOnceAlsoWhenFilesChange() throws {
        for index in 0..<25 { try write(String(format: "file-%02d", index)) }
        let first = try page("Work", limit: 10)
        #expect(first.items.count == 10 && first.total == 25)
        // One before and one after the cursor.
        try FileManager.default.removeItem(at: shared.appending(path: "file-03"))
        try write("file-05b")
        let second = try page("Work", limit: 10, cursor: first.next)
        let third = try page("Work", limit: 10, cursor: second.next)
        #expect(third.next == nil)
        #expect((first.items + second.items + third.items).map(\.name) == (0..<25).map { String(format: "file-%02d", $0) })
        #expect(failure("Work") == nil)
        guard case .filesFailed = files.list(.init(id: 3, path: "Work", page: .init(cursor: "nonsense"))) else { return #expect(Bool(false)) }
    }

    /// Names of 255 bytes, 200 in a page, must still fit in one message.
    @Test func aPageOfLongNamesFitsInAFrame() throws {
        for index in 0..<200 { try write("\(index)-" + String(repeating: "é", count: 120)) }
        var names: Set<String> = []
        var cursor: String?
        repeat {
            let answer = files.list(.init(id: .max, path: "Work", page: .init(limit: 200, cursor: cursor)))
            #expect(try answer.encoded().count + 16 <= 65_535)
            guard case .files(let list) = answer else { return #expect(Bool(false)) }
            names.formUnion(list.items.map(\.name))
            cursor = list.page.next
        } while cursor != nil
        #expect(names.count == 200)
    }

    // MARK: - What stays private

    @Test func neverLeavesASharedFolder() async throws {
        try Data("secret".utf8).write(to: outside.appending(path: "secret.txt"))
        try write("inside.txt")
        try write("sub/x")
        try FileManager.default.createSymbolicLink(at: shared.appending(path: "link"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: shared.appending(path: "link.txt"), withDestinationURL: outside.appending(path: "secret.txt"))
        for path in ["..", "Work/..", "Work/../secret.txt", "Work/link", "Work/link/secret.txt", "Work/link.txt", "/Work", "Work/", "Work//sub", "Work/./sub", "/etc", "etc", "shared", "work\0", "Work/\0"] {
            #expect(failure(path) == .notFound, "\(path.debugDescription)")
            #expect(await read(path) == [.downloadFailed(.init(id: 5, reason: .notFound))], "\(path.debugDescription)")
        }
        #expect(try page("Work").items.map(\.name) == ["sub", "inside.txt"], "links are not listed")
    }

    /// A folder next to the shared one whose name starts the same.
    @Test func aSimilarNameIsNotInside() throws {
        let other = outside.appending(path: "shared-not", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: shared.appending(path: "near"), withDestinationURL: other)
        #expect(failure("Work/near") == .notFound)
    }

    @Test func hiddenFilesStayHidden() async throws {
        try write(".ssh/key")
        try write("Library/cookies")
        try write("open.txt")
        var library = shared.appending(path: "Library", directoryHint: .isDirectory)
        var values = URLResourceValues()
        values.isHidden = true
        try library.setResourceValues(values)
        try FileManager.default.createSymbolicLink(at: shared.appending(path: "way"), withDestinationURL: library)
        #expect(try page("Work").items.map(\.name) == ["open.txt"])
        for path in ["Work/.ssh", "Work/.ssh/key", "Work/Library", "Work/Library/cookies", "Work/way", "Work/way/cookies"] {
            #expect(failure(path) == .notFound, "\(path)")
            #expect(await read(path) == [.downloadFailed(.init(id: 5, reason: .notFound))], "\(path)")
        }
    }

    // MARK: - Files

    @Test func sendsAFileFromTheOffset() async throws {
        let text = String(repeating: "0123456789", count: 20_000)
        try write("big.bin", text)
        let messages = await read("Work/big.bin", from: 100_001)
        guard case .fileStart(let start) = messages.first else { return #expect(Bool(false)) }
        #expect(start.size == 200_000 && start.id == 5)
        #expect(content(messages) == Data(text.utf8.dropFirst(100_001)))
        #expect(messages.last == .fileEnd(.init(id: 5)))
        let rest = await read("Work/big.bin", from: 200_000)
        #expect(rest.count == 2, "nothing is left, which is not a failure")
        #expect(await read("Work/big.bin", from: 200_001) == [.downloadFailed(.init(id: 5, reason: .changed))])
        #expect(await read("Work/big.bin", from: -1) == [.downloadFailed(.init(id: 5, reason: .changed))])
    }

    @Test func anEmptyFileIsComplete() async throws {
        try write("empty", "")
        #expect(await read("Work/empty").count == 2)
    }

    @Test func onlyFilesCanBeRead() async throws {
        try write("folder/x")
        #expect(mkfifo(shared.appending(path: "pipe").path, 0o600) == 0)
        for path in ["Work", "Work/folder", "Work/pipe", "Work/none"] {
            #expect(await read(path) == [.downloadFailed(.init(id: 5, reason: .notFound))], "\(path)")
        }
        #expect(failure("Work/folder/x") == .notFound, "a file is no folder")
        #expect(try page("Work").items.map(\.name) == ["folder"])
    }

    @Test func aFileThatChangesOnTheWayIsNotComplete() async throws {
        try write("log", String(repeating: "a", count: 200_000))
        let url = shared.appending(path: "log")
        let messages = await read("Work/log") { count in
            if count == 2 { try Data(repeating: 98, count: 200_000).write(to: url) }
            return true
        }
        #expect(messages.last == .downloadFailed(.init(id: 5, reason: .changed)))
    }

    @Test func stopsWhenTheFolderIsNoLongerShared() async throws {
        try write("big", String(repeating: "a", count: 300_000))
        let work = SharedFolder(name: "Work", url: shared)
        let other = SharedFolder(name: "Other", url: outside)
        for (left, reason) in [([], .noAccess), ([other], .notFound)] as [([SharedFolder], FileDownloadFailure.Reason)] {
            let now = Mutex([work, other])
            var messages: [PeerMessage.Content] = []
            await MacFiles(folders: { now.withLock { $0 } }).read(.init(id: 5, path: "Work/big", offset: 0)) { message in
                messages.append(message)
                if messages.count == 2 { now.withLock { $0 = left } }
                return true
            }
            #expect(messages.count == 3)
            #expect(messages.last == .downloadFailed(.init(id: 5, reason: reason)))
        }
    }

    @Test func stopsWhenNobodyWantsMore() async throws {
        try write("big", String(repeating: "a", count: 300_000))
        #expect(await read("Work/big") { $0 < 2 }.count == 2)
    }
}
