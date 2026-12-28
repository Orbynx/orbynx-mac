import Foundation
import OrbynxProtocol
import SwiftProtobuf
import Testing
@testable import orbynx_mac

@Suite("SharedFolders")
final class SharedFoldersTests {
    private let suite = "SharedFoldersTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let base = URL.temporaryDirectory.appending(path: "shared-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() { defaults = UserDefaults(suiteName: suite)! }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: base)
    }

    private func folder(_ path: String) throws -> URL {
        let url = base.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func nothingIsSharedAtFirstButTheStatus() {
        let sharing = SharedFolders(defaults: defaults)
        #expect(sharing.folders.isEmpty && sharing.snapshot.folders.isEmpty)
        #expect(sharing.sharesStatus && sharing.snapshot.sharesStatus)
        let state = MacSharing.chosen(in: sharing).state()
        #expect(state.access && !state.sharesFiles)
    }

    @Test func remembersWhatIsShared() throws {
        let sharing = SharedFolders(defaults: defaults)
        try sharing.add(folder("one/Work"))
        try sharing.add(folder("two/Work"))
        try sharing.add(folder("one/Work"))
        #expect(sharing.folders.map(\.name) == ["Work", "Work 2"], "each once, with a name of its own")
        sharing.sharesStatus = false

        let again = SharedFolders(defaults: defaults)
        #expect(again.folders.map(\.name) == ["Work", "Work 2"] && again.snapshot.folders == again.folders)
        #expect(!again.sharesStatus && !again.snapshot.sharesStatus)
        again.remove("Work")
        #expect(again.snapshot.folders.map(\.name) == ["Work 2"])
        #expect(SharedFolders(defaults: defaults).folders.map(\.name) == ["Work 2"], "and it keeps its name")
    }

    @Test func aFolderThatIsGoneIsNotShared() throws {
        let url = try folder("gone")
        try SharedFolders(defaults: defaults).add(url)
        try FileManager.default.removeItem(at: url)
        #expect(SharedFolders(defaults: defaults).folders.isEmpty)
    }

    /// Phones use the name in paths.
    @Test func theNameCanBeUsedInAPath() throws {
        let sharing = SharedFolders(defaults: defaults)
        try sharing.add(folder(".config"))
        let name = try #require(sharing.folders.first?.name)
        #expect(!name.hasPrefix(".") && !name.contains("/") && !name.isEmpty)
        let list = MacSharing.chosen(in: sharing).list(.init(id: 1, path: name, page: .init()))
        guard case .files = list else { return #expect(Bool(false)) }
    }

    @Test func aStatusThatIsNotSharedSaysNothing() throws {
        let sharing = SharedFolders(defaults: defaults)
        sharing.sharesStatus = false
        try sharing.add(folder("x"))
        #expect(MacSharing.chosen(in: sharing).state() == .with { $0.sharesFiles = true })
    }
}
