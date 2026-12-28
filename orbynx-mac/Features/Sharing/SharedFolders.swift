import Foundation
import Observation
import OrbynxProtocol
import Synchronization

/// A folder that this Mac's user shares with their phones.
nonisolated struct SharedFolder: Identifiable, Equatable, Sendable {
    /// What phones see. No other shared folder has it.
    let name: String
    let url: URL

    var id: String { name }
}

/// What this Mac's user shares with their linked phones: folders, and how this
/// Mac is doing. No folder is shared until the user picks one.
@Observable
final class SharedFolders {
    static let foldersKey = "orbynx.shared-folders"
    static let statusKey = "orbynx.shares-status"

    private(set) var folders: [SharedFolder] = []
    /// Whether phones see the battery, storage and the like.
    var sharesStatus: Bool {
        didSet {
            defaults.set(sharesStatus, forKey: Self.statusKey)
            snapshot.update(folders, sharesStatus)
        }
    }

    /// The same for other threads.
    @ObservationIgnored let snapshot = Snapshot()
    @ObservationIgnored private let defaults: UserDefaults
    /// By the name of the folder.
    @ObservationIgnored private var bookmarks: [String: Data] = [:]
    /// The names of those that the sandbox opened, and has to close again.
    @ObservationIgnored private var opened: Set<String> = []

    nonisolated final class Snapshot: Sendable {
        private let state = Mutex<(folders: [SharedFolder], sharesStatus: Bool)>(([], false))

        var folders: [SharedFolder] { state.withLock { $0.folders } }
        var sharesStatus: Bool { state.withLock { $0.sharesStatus } }

        fileprivate func update(_ folders: [SharedFolder], _ sharesStatus: Bool) {
            state.withLock { $0 = (folders, sharesStatus) }
        }
    }

    private struct Saved: Codable {
        let name: String
        let bookmark: Data
    }

    /// A folder that is gone is not shared any more.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sharesStatus = defaults.object(forKey: Self.statusKey) as? Bool ?? true
        let saved = defaults.data(forKey: Self.foldersKey).flatMap { try? JSONDecoder().decode([Saved].self, from: $0) } ?? []
        for item in saved {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: item.bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale) else { continue }
            // The sandbox opens it for as long as it is shared.
            if url.startAccessingSecurityScopedResource() { opened.insert(item.name) }
            folders.append(SharedFolder(name: item.name, url: url))
            bookmarks[item.name] = isStale ? (try? Self.bookmark(url)) ?? item.bookmark : item.bookmark
        }
        snapshot.update(folders, sharesStatus)
    }

    isolated deinit { for folder in folders { close(folder) } }

    /// Shares a folder that the user picked. Only the bookmark lets the
    /// sandboxed app use it after a restart.
    func add(_ url: URL) throws {
        let isNew = !folders.contains { $0.url.standardizedFileURL.path == url.standardizedFileURL.path }
        guard isNew else { return }
        let isScoped = url.startAccessingSecurityScopedResource()
        do {
            let name = freeName(for: url)
            bookmarks[name] = try Self.bookmark(url)
            folders.append(SharedFolder(name: name, url: url))
            if isScoped { opened.insert(name) }
            save()
        } catch {
            if isScoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    func remove(_ id: SharedFolder.ID) {
        guard let index = folders.firstIndex(where: { $0.id == id }) else { return }
        close(folders.remove(at: index))
        bookmarks[id] = nil
        save()
    }

    private func close(_ folder: SharedFolder) {
        if opened.remove(folder.name) != nil { folder.url.stopAccessingSecurityScopedResource() }
    }

    /// Phones use it in paths, so it can't start with a dot or have a slash.
    private func freeName(for url: URL) -> String {
        // The top of a disk is called "/".
        let last = url.lastPathComponent
        let base = LocalName.safe(last == "/" ? "Macintosh HD" : last)
        return (1...).lazy.map { LocalName.numbered(base, $0) }.first { name in !self.folders.contains { $0.name == name } }!
    }

    private func save() {
        let saved = folders.compactMap { folder in bookmarks[folder.name].map { Saved(name: folder.name, bookmark: $0) } }
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.foldersKey)
        snapshot.update(folders, sharesStatus)
    }

    /// Orbynx never needs to change what is in it.
    private static func bookmark(_ url: URL) throws -> Data {
        try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])
    }
}

extension MacSharing {
    /// What the user of this Mac chose in the settings.
    static func chosen(in folders: SharedFolders) -> MacSharing {
        let (snapshot, status) = (folders.snapshot, MacStatus())
        let files = MacFiles { snapshot.folders }
        return MacSharing(
            state: {
                var state = snapshot.sharesStatus ? status.read() : .init()
                (state.access, state.sharesFiles) = (snapshot.sharesStatus, !snapshot.folders.isEmpty)
                return state
            },
            list: files.list, read: files.read
        )
    }
}
