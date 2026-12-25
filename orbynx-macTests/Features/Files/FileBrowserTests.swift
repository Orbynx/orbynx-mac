import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// Browsing a made-up phone. The test decides when it answers.
@Suite("FileBrowser", .timeLimit(.minutes(1)))
final class FileBrowserTests {
    private struct Request: Equatable {
        let path: String
        let page: PageRequest
    }

    private var requests: [Request] = []
    private var folders: [String: [FileEntry]] = [
        "": [folder("DCIM"), folder("Music"), file("a.txt")],
        "DCIM": [folder("Camera")],
        "DCIM/Camera": (0..<25).map { file("IMG_\($0).jpg") },
        "Music": [],
    ]
    private var failure: FileListError?
    private var isSlow = false
    /// Keeps the test alive: a request can end after it.
    private lazy var browser = FileBrowser(pageSize: 10, patienceTime: .milliseconds(40)) { [self] path, page throws(FileListError) in
        try await answer(path, page)
    }

    private nonisolated static func folder(_ name: String) -> FileEntry { .init(name: name, kind: .folder, modified: 1) }
    private nonisolated static func file(_ name: String) -> FileEntry { .init(name: name, kind: .file, modified: 1, size: 5) }

    private func answer(_ path: String, _ page: PageRequest) async throws(FileListError) -> Page<FileEntry> {
        requests.append(.init(path: path, page: page))
        let error = failure
        while isSlow { try? await Task.sleep(for: .milliseconds(2)) }
        if let error { throw error }
        guard let entries = folders[path] else { throw .notFound }
        let start = Int(page.cursor) ?? 0
        let end = min(entries.count, start + Int(page.limit))
        return Page(items: Array(entries[start..<end]), next: end < entries.count ? "\(end)" : nil, total: entries.count)
    }

    private var names: [String] { browser.listing.entries.map(\.name) }

    private func loaded(_ path: String) async throws {
        try await eventually("\(path) is loaded") { browser.listing.status == .loaded && browser.listing.path.joined(separator: "/") == path }
    }

    private func openCamera() async throws {
        browser.connected()
        try await loaded("")
        browser.open(Self.folder("DCIM"))
        try await loaded("DCIM")
        browser.open(Self.folder("Camera"))
        try await loaded("DCIM/Camera")
    }

    @Test func startsAtTheTopOnceThePhoneIsConnected() async throws {
        #expect(browser.listing.status == .waiting && requests.isEmpty)
        browser.connected()
        #expect(browser.listing.status == .loading)
        try await loaded("")
        #expect(names == ["DCIM", "Music", "a.txt"])
        browser.connected()
        #expect(requests.count == 1, "connecting again keeps the folder")
    }

    @Test func opensFoldersAndGoesBack() async throws {
        try await openCamera()
        #expect(browser.listing.path == ["DCIM", "Camera"] && browser.wentDeeper)
        browser.open(Self.file("IMG_1.jpg"))
        browser.goBack(to: 2)
        browser.goBack(to: -1)
        #expect(browser.listing.path == ["DCIM", "Camera"], "neither goes anywhere")
        browser.goBack(to: 1)
        try await loaded("DCIM")
        #expect(!browser.wentDeeper)
        try await eventually("asked again") { requests.count == 4 }
        browser.goBack(to: 0)
        try await loaded("")
        try await eventually("asked again") { requests.count == 5 }
        #expect(requests.map(\.path) == ["", "DCIM", "DCIM/Camera", "DCIM", ""])
    }

    @Test func theLastFolderStaysUntilTheNextOneIsHere() async throws {
        browser.connected()
        try await loaded("")
        isSlow = true
        browser.open(Self.folder("DCIM"))
        #expect(browser.path == ["DCIM"], "the breadcrumbs follow at once")
        #expect(browser.listing.path.isEmpty && names.count == 3)
        try await eventually("it takes long") { browser.listing == .init(path: ["DCIM"], status: .loading) }
        isSlow = false
        try await loaded("DCIM")
        try await Task.sleep(for: .milliseconds(60))
        #expect(browser.listing.status == .loaded, "a quick answer is not replaced by loading")
    }

    @Test func goingBackShowsTheFolderAtOnce() async throws {
        try await openCamera()
        browser.loadMore()
        try await eventually("two pages") { names.count == 20 }
        folders["DCIM/Camera/Old"] = []
        browser.open(Self.folder("Old"))
        try await loaded("DCIM/Camera/Old")

        browser.goBack(to: 2)
        #expect(browser.listing.status == .loaded && names.count == 20, "without waiting for the phone")
        browser.loadMore() // Waits for the phone's answer about the folder.
        try await eventually("the rest") { names.count == 25 }
        #expect(names == folders["DCIM/Camera"]?.map(\.name), "nothing changed, so the pages stayed")
    }

    @Test func goingBackShowsWhatChangedMeanwhile() async throws {
        try await openCamera()
        folders["DCIM"] = [Self.folder("Camera"), Self.folder("New")]
        browser.goBack(to: 1)
        #expect(names == ["Camera"])
        try await eventually("the new folder") { names == ["Camera", "New"] }

        folders[""] = nil
        browser.goBack(to: 0)
        try await eventually("it is gone") { browser.listing.status == .failed(.notFound) }
    }

    @Test func goingBackToAChangedFolderLoadsAsMuchAsBefore() async throws {
        try await openCamera()
        browser.loadMore()
        try await eventually("two pages") { names.count == 20 }
        folders["DCIM/Camera/Old"] = []
        browser.open(Self.folder("Old"))
        try await loaded("DCIM/Camera/Old")
        folders["DCIM/Camera"]?.insert(Self.file("new.jpg"), at: 0)
        browser.goBack(to: 2)
        try await eventually("the new file") { names.first == "new.jpg" }
        #expect(names.count == 20 && browser.listing.hasMore)
    }

    @Test func remembersHowFarTheFoldersAboveAreScrolled() async throws {
        browser.connected()
        try await loaded("")
        browser.scrolled(to: 300, in: [])
        browser.open(Self.folder("DCIM"))
        try await loaded("DCIM")
        browser.scrolled(to: 500, in: ["DCIM"])
        browser.scrolled(to: 0, in: []) // It is on its way out.
        browser.goBack(to: 0)
        #expect(browser.scrollOffset(of: []) == 300)
        browser.open(Self.folder("DCIM"))
        try await loaded("DCIM")
        #expect(browser.scrollOffset(of: ["DCIM"]) == 0, "a folder that is opened starts at the top")
    }

    @Test func goingBackWorksWithoutThePhone() async throws {
        try await openCamera()
        failure = .offline
        browser.goBack(to: 0)
        try await eventually("asked") { requests.count == 4 }
        try await Task.sleep(for: .milliseconds(20))
        #expect(browser.listing.status == .loaded && names.count == 3)
    }

    @Test func loadsPageAfterPage() async throws {
        try await openCamera()
        #expect(browser.listing.entries.count == 10 && browser.listing.total == 25 && browser.listing.hasMore)
        browser.loadMore()
        browser.loadMore() // One at a time.
        try await eventually("two pages") { browser.listing.entries.count == 20 }
        browser.loadMore()
        try await eventually("all") { browser.listing.entries.count == 25 }
        #expect(!browser.listing.hasMore)
        browser.loadMore()
        #expect(requests.suffix(3).map(\.page) == [.init(limit: 10), .init(limit: 10, cursor: "10"), .init(limit: 10, cursor: "20")])
        #expect(names == folders["DCIM/Camera"]?.map(\.name))
    }

    @Test func anEntryThatComesTwiceIsShownOnce() async throws {
        try await openCamera()
        folders["DCIM/Camera"]?.insert(Self.file("new.jpg"), at: 0) // Moves the others.
        browser.loadMore()
        try await eventually("more") { browser.listing.entries.count > 10 }
        #expect(Set(names).count == names.count)
    }

    @Test func theAnswerForAFolderThatWasLeftIsIgnored() async throws {
        browser.connected()
        try await loaded("")
        isSlow = true
        browser.open(Self.folder("DCIM"))
        try await eventually("asked") { requests.count == 2 }
        browser.goBack(to: 0)
        browser.open(Self.folder("Music"))
        isSlow = false
        try await loaded("Music")
        try await Task.sleep(for: .milliseconds(30))
        #expect(browser.listing.path == ["Music"] && names.isEmpty)
    }

    @Test func aFailedPageCanBeTriedAgain() async throws {
        try await openCamera()
        failure = .timedOut
        browser.loadMore()
        try await eventually("failed") { browser.listing.couldNotLoadMore }
        #expect(browser.listing.entries.count == 10 && browser.listing.status == .loaded, "what is there stays")
        failure = nil
        browser.loadMore()
        #expect(!browser.listing.couldNotLoadMore)
        try await eventually("more") { browser.listing.entries.count == 20 }
    }

    @Test func aFailedFolderCanBeTriedAgain() async throws {
        failure = .noAccess
        browser.connected()
        try await eventually("failed") { browser.listing.status == .failed(.noAccess) }
        failure = nil
        browser.reload()
        try await loaded("")
    }

    /// An old phone app ends the session when it is asked. Asking by itself
    /// after each reconnection would go on forever.
    @Test func onlyAPhoneThatWasAwayIsAskedAgainByItself() async throws {
        failure = .disconnected
        browser.connected()
        try await eventually("failed") { browser.listing.status == .failed(.disconnected) }
        browser.connected()
        #expect(requests.count == 1)

        failure = .offline
        browser.reload()
        try await eventually("failed") { browser.listing.status == .failed(.offline) }
        failure = nil
        browser.connected()
        try await loaded("")
    }

    @Test func reloadingKeepsTheFilesAndTheirSelection() async throws {
        try await openCamera()
        browser.toggle(Self.file("IMG_1.jpg"))
        browser.toggle(Self.file("IMG_2.jpg"))
        folders["DCIM/Camera"]?.removeAll { $0.name == "IMG_1.jpg" }
        isSlow = true
        browser.reload()
        #expect(browser.isReloading && browser.listing.status == .loaded && names.count == 10)
        isSlow = false
        try await eventually("reloaded") { !browser.isReloading }
        #expect(!names.contains("IMG_1.jpg"))
        #expect(browser.selectedEntries.map(\.name) == ["IMG_2.jpg"])
    }

    @Test func selectsSeveral() async throws {
        try await openCamera()
        let entries = browser.listing.entries
        browser.selectRange(to: entries[3]) // Nothing to start from: only this one.
        browser.selectRange(to: entries[1])
        #expect(browser.selectedEntries.map(\.name) == ["IMG_1.jpg", "IMG_2.jpg", "IMG_3.jpg"])
        browser.toggle(entries[2])
        browser.toggle(entries[7])
        #expect(browser.selectedEntries.map(\.name) == ["IMG_1.jpg", "IMG_3.jpg", "IMG_7.jpg"])

        browser.selectAll()
        #expect(browser.isEverythingSelected && browser.selection.count == 10)
        browser.loadMore()
        try await eventually("more") { browser.listing.entries.count == 20 }
        #expect(!browser.isEverythingSelected && browser.selection.count == 10)
        browser.goBack(to: 0)
        #expect(browser.selection.isEmpty, "a selection belongs to its folder")
    }
}
