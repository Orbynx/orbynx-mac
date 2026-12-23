import Foundation
import Testing
@testable import orbynx_mac

@Suite("DownloadLocation")
final class DownloadLocationTests {
    private let suite = "DownloadLocationTests-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() { defaults = UserDefaults(suiteName: suite)! }
    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    @Test func startsInTheUsersHomeNotInTheSandbox() {
        let location = DownloadLocation(defaults: defaults)
        #expect(location.isDefault)
        #expect(location.displayPath == "~/orbynx/downloads")
        #expect(location.folder.path == "/Users/\(NSUserName())/orbynx/downloads")
    }

    @Test func remembersAnotherFolderUntilReset() throws {
        let folder = URL.temporaryDirectory.appending(path: "downloads-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try DownloadLocation(defaults: defaults).choose(folder)

        let again = DownloadLocation(defaults: defaults)
        #expect(!again.isDefault)
        #expect(again.folder.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
        again.reset()
        #expect(DownloadLocation(defaults: defaults).isDefault)
    }

    @Test func aFolderThatIsGoneFallsBack() throws {
        let folder = URL.temporaryDirectory.appending(path: "downloads-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try DownloadLocation(defaults: defaults).choose(folder)
        try FileManager.default.removeItem(at: folder)
        #expect(DownloadLocation(defaults: defaults).isDefault)
    }
}
