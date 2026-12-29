import Foundation
import OrbynxProtocol
import Synchronization

/// A file or folder that is not complete yet, next to where it will be. It has
/// another name until then, so nobody opens half a file by mistake.
///
/// It deletes itself unless `finish` was called, also when it is forgotten.
nonisolated final class PartialItem: Sendable {
    static let fileExtension = "orbynxdownload"

    let url: URL
    private let name: String
    private let access: FolderAccess
    private let isOver = Mutex(false)

    private init(url: URL, name: String, access: FolderAccess) {
        (self.url, self.name, self.access) = (url, name, access)
    }

    deinit { discard() }

    /// - Parameters:
    ///   - name: from the phone, so it can be anything.
    ///   - createsFolder: whether `folder` may be missing.
    @concurrent static func create(
        _ name: String, isFolder: Bool, in folder: URL, createsFolder: Bool
    ) async throws -> PartialItem {
        let access = FolderAccess(folder)
        if createsFolder { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let name = LocalName.safe(name)
        let url = try LocalName.firstFree(name + "." + fileExtension, in: folder) { url in
            let path = url.path(percentEncoded: false)
            if isFolder { return mkdir(path, 0o755) == 0 ? nil : errno }
            let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
            guard descriptor >= 0 else { return errno }
            close(descriptor)
            return nil
        }
        return PartialItem(url: url, name: name, access: access)
    }

    /// Gives it its real name, or a similar one if that is taken. It never
    /// replaces a file.
    ///
    /// - Parameter path: a name that was not known at first, after the folders
    ///   that it goes in. From the phone, so it can be anything.
    @concurrent func finish(as path: [String] = []) async throws -> SavedItem {
        var folder = url.deletingLastPathComponent()
        let names = path.isEmpty ? [name] : path.map(LocalName.safe)
        if names.count > 1 {
            for name in names.dropLast() { folder.append(path: name, directoryHint: .isDirectory) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let target = try LocalName.firstFree(names[names.count - 1], in: folder) { target in
            let (old, new) = (url.path(percentEncoded: false), target.path(percentEncoded: false))
            if renamex_np(old, new, UInt32(RENAME_EXCL)) == 0 { return nil }
            guard errno == ENOTSUP else { return errno }
            // Some disks, such as USB sticks, can only be asked first.
            if Darwin.access(new, F_OK) == 0 { return EEXIST }
            return rename(old, new) == 0 ? nil : errno
        }
        isOver.withLock { $0 = true }
        return SavedItem(url: target, access: access)
    }

    /// Deletes it.
    func discard() {
        guard isOver.withLock({ isOver in defer { isOver = true }; return !isOver }) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// A complete download. It can be opened while this is kept.
nonisolated struct SavedItem: Sendable {
    let url: URL
    fileprivate let access: FolderAccess

    var exists: Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }
}

/// Lets the sandboxed app use a folder that the user picked, while it is kept.
nonisolated private final class FolderAccess: Sendable {
    private let folder: URL
    private let isScoped: Bool

    init(_ folder: URL) {
        self.folder = folder
        isScoped = folder.startAccessingSecurityScopedResource()
    }

    deinit { if isScoped { folder.stopAccessingSecurityScopedResource() } }
}

/// Names on this Mac for files of a phone.
nonisolated enum LocalName {
    /// The most bytes a name can have on the disk.
    static let maxLength = 255
    /// Room for a number and for `PartialItem.fileExtension`.
    private static let reserve = 24

    /// Without characters that mislead, not hidden, and short enough.
    static func safe(_ name: String) -> String {
        var name = FileEntry(name: name, kind: .file, modified: 0).displayName
            .replacingOccurrences(of: "/", with: "_")
        if name.isEmpty || name.hasPrefix(".") { name = "_" + name.dropFirst() }
        let (base, ending) = split(name)
        var short = Substring(base)
        while short.utf8.count + ending.utf8.count > maxLength - reserve, !short.isEmpty { short.removeLast() }
        return short + ending
    }

    /// Such as "a 2.jpg".
    static func numbered(_ name: String, _ number: Int) -> String {
        guard number > 1 else { return name }
        let (base, ending) = split(name)
        return "\(base) \(number)\(ending)"
    }

    /// Tries `name`, then others like it, until `make` succeeds.
    /// - Parameter make: returns `errno` if it failed.
    static func firstFree(_ name: String, in folder: URL, _ make: (URL) -> Int32?) throws -> URL {
        for number in 1...10_000 {
            let url = folder.appending(path: numbered(name, number), directoryHint: .notDirectory)
            guard let error = make(url) else { return url }
            guard error == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO) }
        }
        throw POSIXError(.EEXIST)
    }

    /// The ending has the dot. Empty if there is none, or if it is too long to be one.
    private static func split(_ name: String) -> (base: String, ending: String) {
        // "a.jpg.orbynxdownload" is numbered before ".jpg".
        let suffix = "." + PartialItem.fileExtension
        if name.hasSuffix(suffix) {
            let (base, ending) = split(String(name.dropLast(suffix.count)))
            return (base, ending + suffix)
        }
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex, name[dot...].utf8.count <= 20 else { return (name, "") }
        return (String(name[..<dot]), String(name[dot...]))
    }
}
