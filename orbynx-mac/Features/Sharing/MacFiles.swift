import Foundation
import OrbynxProtocol
import SwiftProtobuf
import UniformTypeIdentifiers

/// Lists the folders that this Mac's user shares with their phones, one page at
/// a time, and reads the files in them. A phone does the same for this Mac
/// (`PhoneFiles` in the Android app).
///
/// It only reads, and never leaves a shared folder. It leaves out hidden files,
/// also when a phone asks for one by its name: in a home folder, those hold
/// keys, passwords and cookies. File names are private: never log them.
nonisolated struct MacFiles: Sendable {
    /// The most bytes of all entries in one page. It leaves room for the rest of the message in one frame.
    private static let maxPageBytes = 56_000

    /// The folders that are shared now.
    let folders: @Sendable () -> [SharedFolder]

    private struct Failure: Error {
        let reason: FileListFailure.Reason
    }

    /// The file is not the one it was when it was opened, or when the phone got the first part.
    private struct Changed: Error {}

    // MARK: - Folders

    /// Always has an answer: `files` or `filesFailed`.
    func list(_ request: FileListRequest) -> PeerMessage.Content {
        do {
            let page = try request.path.isEmpty ? top(request.page) : page(of: locate(request.path), request.page)
            return .files(.init(id: request.id, page: page))
        } catch {
            return .filesFailed(.init(id: request.id, reason: (error as? Failure)?.reason ?? .unreadable))
        }
    }

    private func top(_ request: PageRequest) throws -> Page<FileEntry> {
        let folders = folders()
        if folders.isEmpty { throw Failure(reason: .noAccess) }
        let children = folders.map { Child(url: $0.url, name: $0.name, isFolder: true, size: 0, modified: modified($0.url)) }
        return try page(of: children, request)
    }

    private func page(of folder: URL, _ request: PageRequest) throws -> Page<FileEntry> {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false), isDirectory: &isFolder), isFolder.boolValue else {
            throw Failure(reason: .notFound)
        }
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        return try page(of: urls.compactMap { url in
            // Links, devices and what is gone already are left out.
            guard let values = try? url.resourceValues(forKeys: keys), values.isDirectory == true || values.isRegularFile == true else { return nil }
            return Child(
                url: url, name: url.lastPathComponent, isFolder: values.isDirectory == true, size: Int64(values.fileSize ?? 0),
                modified: Self.seconds(values.contentModificationDate)
            )
        }, request)
    }

    private func page(of children: [Child], _ request: PageRequest) throws -> Page<FileEntry> {
        var rest = children.sorted { $0.position < $1.position }[...]
        if request.hasCursor {
            guard let last = Position(cursor: request.cursor) else { throw Failure(reason: .unreadable) }
            // By position, not by number: files can come and go between two pages.
            rest = rest.drop { !(last < $0.position) }
        }
        var items: [FileEntry] = []
        var bytes = 0
        for child in rest.prefix(min(max(1, Int(request.limit)), PageRequest.maxLimit)) {
            let entry = entry(child)
            // Its tag and length come on top.
            bytes += ((try? entry.serializedData().count) ?? 0) + 4
            if !items.isEmpty, bytes > Self.maxPageBytes { break }
            items.append(entry)
        }
        let next = items.count < rest.count ? rest[rest.startIndex + items.count - 1].position.cursor : nil
        return Page(items: items, next: next, total: children.count)
    }

    private func entry(_ child: Child) -> FileEntry {
        guard child.isFolder else {
            let type = UTType(filenameExtension: child.url.pathExtension)?.preferredMIMEType
            return FileEntry(name: child.name, kind: .file, modified: child.modified, size: child.size, type: type.flatMap { $0.utf8.count <= 255 ? $0 : nil })
        }
        let content = try? FileManager.default.contentsOfDirectory(at: child.url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return FileEntry(name: child.name, kind: .folder, modified: child.modified, items: content.map { Int32(clamping: $0.count) })
    }

    // MARK: - Files

    /// The whole answer to a request for a file, one message after the other.
    /// It stops when `send` returns `false`.
    func read(_ request: FileDownloadRequest, _ send: (PeerMessage.Content) async -> Bool) async {
        do {
            guard try await sendContent(request, send) else { return }
            _ = await send(.fileEnd(.init(id: request.id)))
        } catch {
            let reason: FileDownloadFailure.Reason = switch error {
            case is Changed: .changed
            case let failure as Failure where failure.reason == .noAccess: .noAccess
            case let failure as Failure where failure.reason == .notFound: .notFound
            default: .unreadable
            }
            _ = await send(.downloadFailed(.init(id: request.id, reason: reason)))
        }
    }

    /// - Returns: `false` if `send` stopped it.
    private func sendContent(_ request: FileDownloadRequest, _ send: (PeerMessage.Content) async -> Bool) async throws -> Bool {
        if folders().isEmpty { throw Failure(reason: .noAccess) }
        let path = try locate(request.path).path(percentEncoded: false)
        // A pipe would wait here for someone who writes.
        let file = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        guard file >= 0 else { throw Failure(reason: errno == ENOENT ? .notFound : .unreadable) }
        defer { close(file) }
        guard let version = Version(file: file) else { throw Failure(reason: .notFound) }
        guard (0...version.size).contains(request.offset) else { throw Changed() }
        guard await send(.fileStart(.init(id: request.id, size: version.size, modified: max(0, version.seconds)))) else { return false }
        var position = request.offset
        while position < version.size {
            // This Mac's user may have stopped sharing it meanwhile.
            _ = try sharedFolder(of: request.path)
            var bytes = Data(count: Int(min(Int64(FileData.chunkLength), version.size - position)))
            let count = bytes.withUnsafeMutableBytes { pread(file, $0.baseAddress, $0.count, position) }
            guard count >= 0 else { throw Failure(reason: .unreadable) }
            guard count > 0 else { throw Changed() }
            position += Int64(count)
            guard await send(.fileData(.init(id: request.id, content: bytes.prefix(count)))) else { return false }
        }
        // Otherwise the phone could have one half of the old file and one of the new.
        guard Version(path: path) == version else { throw Changed() }
        return true
    }

    private struct Version: Equatable {
        let size: Int64
        let seconds: Int64
        private let nanoseconds: Int
        private let number: UInt64

        /// `nil` if it isn't a normal file.
        init?(file: Int32) { self.init { fstat(file, &$0) } }
        init?(path: String) { self.init { lstat(path, &$0) } }

        private init?(_ read: (inout stat) -> Int32) {
            var info = stat()
            guard read(&info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            (size, seconds) = (info.st_size, Int64(info.st_mtimespec.tv_sec))
            (nanoseconds, number) = (info.st_mtimespec.tv_nsec, info.st_ino)
        }
    }

    // MARK: - Paths

    /// The first part of a path is the name of a shared folder.
    private func sharedFolder(of path: String) throws -> SharedFolder {
        let folders = folders()
        if folders.isEmpty { throw Failure(reason: .noAccess) }
        let name = path.prefix { $0 != "/" }
        guard let folder = folders.first(where: { $0.name == name }) else { throw Failure(reason: .notFound) }
        return folder
    }

    /// The path comes from the network.
    private func locate(_ path: String) throws -> URL {
        let folder = try sharedFolder(of: path)
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.utf8.contains(0) }) else { throw Failure(reason: .notFound) }
        // Follows links, which could lead out, or to something hidden.
        guard let top = Self.realPath(folder.url.path(percentEncoded: false)),
              let target = Self.realPath(parts.dropFirst().reduce(folder.url) { $0.appending(path: $1, directoryHint: .notDirectory) }.path(percentEncoded: false))
        else { throw Failure(reason: .notFound) }
        let (topParts, targetParts) = (top.split(separator: "/"), target.split(separator: "/"))
        guard targetParts.starts(with: topParts) else { throw Failure(reason: .notFound) }
        var url = URL(filePath: top, directoryHint: .isDirectory)
        for part in targetParts.dropFirst(topParts.count) {
            url.append(path: String(part), directoryHint: .notDirectory)
            // Finder doesn't show these either, such as the user's Library.
            guard (try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden) == false else { throw Failure(reason: .notFound) }
        }
        return url
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private func modified(_ url: URL) -> Int64 {
        Self.seconds(try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    }

    private static func seconds(_ date: Date?) -> Int64 { max(0, Int64(date?.timeIntervalSince1970 ?? 0)) }

    private struct Child {
        let url: URL
        let name: String
        let isFolder: Bool
        let size: Int64
        let modified: Int64

        var position: Position { Position(isFile: !isFolder, name: name) }
    }

    /// Where an entry belongs in its folder. Written as text, it is the cursor of a page.
    private struct Position: Comparable {
        let isFile: Bool
        let name: String

        init(isFile: Bool, name: String) { (self.isFile, self.name) = (isFile, name) }

        init?(cursor: String) {
            guard let kind = cursor.first, kind == "d" || kind == "f" else { return nil }
            self.init(isFile: kind == "f", name: String(cursor.dropFirst()))
        }

        var cursor: String { (isFile ? "f" : "d") + name }

        /// Folders first, then by name. The exact name last, because "a" and "A" can both exist.
        static func < (a: Position, b: Position) -> Bool {
            if a.isFile != b.isFile { return b.isFile }
            let (first, second) = (a.name.lowercased(), b.name.lowercased())
            if first != second { return first < second }
            return a.name.utf8.lexicographicallyPrecedes(b.name.utf8)
        }

        static func == (a: Position, b: Position) -> Bool { a.isFile == b.isFile && a.name.utf8.elementsEqual(b.name.utf8) }
    }
}
