import Foundation
import UniformTypeIdentifiers

/// A file or folder that the user put in the send box. It stays where it is on
/// the disk, and is read only when a phone collects it. Private: never log it.
nonisolated struct BoxFile: Identifiable, Equatable, Sendable {
    let id = UUID()
    let url: URL
    let isFolder: Bool
    /// `nil` for a folder.
    let size: Int64?
    /// A copy that Orbynx got from another app, such as a photo without a file
    /// of its own. It is deleted when the box doesn't need it any more.
    let copy: TemporaryCopy?

    var name: String { url.lastPathComponent }
    /// The MIME type.
    var type: String? { isFolder ? nil : Self.type(of: url) }

    /// `nil` if it is gone, or neither a file nor a folder.
    init?(url: URL, copy: TemporaryCopy? = nil) {
        // The user means what a link leads to.
        let target = url.resolvingSymlinksInPath()
        guard let values = try? target.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]),
              values.isDirectory == true || values.isRegularFile == true else { return nil }
        self.url = target
        isFolder = values.isDirectory == true
        size = isFolder ? nil : Int64(values.fileSize ?? 0)
        self.copy = copy
    }

    /// Reads what they are. Not on the main actor: a network disk can be slow.
    @concurrent static func read(_ urls: [URL], copy: TemporaryCopy? = nil) async -> [BoxFile] {
        urls.compactMap { BoxFile(url: $0, copy: copy) }
    }

    static func type(of url: URL) -> String? {
        UTType(filenameExtension: url.pathExtension)?.preferredMIMEType.flatMap { $0.utf8.count <= 255 ? $0 : nil }
    }

    static func == (a: BoxFile, b: BoxFile) -> Bool { a.id == b.id }
}

/// A folder of its own for files from other apps. It is deleted with the last
/// `BoxFile` that uses it.
nonisolated final class TemporaryCopy: Sendable {
    let folder: URL

    private static let parent = URL.temporaryDirectory.appending(path: "send-box", directoryHint: .isDirectory)

    init() throws {
        folder = Self.parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// What is left from the last time, if the app didn't quit normally.
    static func removeAll() { try? FileManager.default.removeItem(at: parent) }
}
