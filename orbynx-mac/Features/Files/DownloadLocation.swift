import Foundation
import Observation

/// Where files from phones are saved. The user can change it, which is for the
/// next downloads only.
@Observable
final class DownloadLocation {
    static let shared = DownloadLocation()
    static let defaultsKey = "orbynx.download-location"

    /// `~/orbynx/downloads`. In the user's real home folder: the usual APIs
    /// return the one inside the app's sandbox.
    static let defaultFolder: URL = {
        let home = getpwuid(getuid()).flatMap { String(cString: $0.pointee.pw_dir, encoding: .utf8) } ?? NSHomeDirectory()
        return URL(filePath: home, directoryHint: .isDirectory).appending(path: "orbynx/downloads", directoryHint: .isDirectory)
    }()

    private(set) var folder: URL
    @ObservationIgnored private let defaults: UserDefaults

    var isDefault: Bool { folder.path == Self.defaultFolder.path }

    /// Such as `~/orbynx/downloads`.
    var displayPath: String { Self.displayPath(of: folder) }

    /// The path of any folder, short if it is in the user's home folder.
    static func displayPath(of folder: URL) -> String {
        let home = defaultFolder.deletingLastPathComponent().deletingLastPathComponent().path(percentEncoded: false)
        let path = folder.path(percentEncoded: false)
        let short = path.hasPrefix(home) ? "~/" + path.dropFirst(home.count) : path
        return short.count > 2 && short.hasSuffix("/") ? String(short.dropLast()) : short
    }

    /// A folder that is gone falls back to the default one.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var isStale = false
        let chosen = defaults.data(forKey: Self.defaultsKey).flatMap {
            try? URL(resolvingBookmarkData: $0, options: .withSecurityScope, bookmarkDataIsStale: &isStale)
        }
        folder = chosen ?? Self.defaultFolder
        if let chosen, isStale { try? choose(chosen) }
    }

    /// Remembers a folder that the user picked. Only the bookmark lets the
    /// sandboxed app use it after a restart.
    func choose(_ folder: URL) throws {
        let isScoped = folder.startAccessingSecurityScopedResource()
        defer { if isScoped { folder.stopAccessingSecurityScopedResource() } }
        defaults.set(try folder.bookmarkData(options: .withSecurityScope), forKey: Self.defaultsKey)
        self.folder = folder
    }

    func reset() {
        defaults.removeObject(forKey: Self.defaultsKey)
        folder = Self.defaultFolder
    }
}
