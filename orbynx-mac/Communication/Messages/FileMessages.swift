import Foundation

/// Asks for the content of one folder. Shared contract with Android.
nonisolated struct FileListRequest: Codable, Equatable, Sendable {
    /// Chosen by this Mac. The answer repeats it.
    let id: Int
    /// From the top of the shared storage, such as `DCIM/Camera`. Empty for
    /// the top itself.
    let path: String
    let page: PageRequest
}

/// The answer to a `FileListRequest`: folders first, then files, both by name.
nonisolated struct FileList: Codable, Equatable, Sendable {
    let id: Int
    let page: Page<FileEntry>

    var isValid: Bool { page.isValid && page.items.allSatisfy(\.isValid) }
}

/// The other answer to a `FileListRequest`, to a `PhotoListRequest` and to an
/// `AlbumListRequest`.
nonisolated struct FileListFailure: Codable, Equatable, Sendable {
    nonisolated enum Reason: String, Codable, Sendable {
        /// The phone's user has not allowed Orbynx to read the files.
        case noAccess
        /// There is no such folder, or no longer.
        case notFound
        /// Android doesn't let Orbynx read this folder, or the storage failed.
        case unreadable
    }

    let id: Int
    let reason: Reason

    init(id: Int, reason: Reason) {
        (self.id, self.reason) = (id, reason)
    }

    /// A newer phone may know more reasons.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(Int.self, forKey: .id)
        reason = Reason(rawValue: try values.decode(String.self, forKey: .reason)) ?? .unreadable
    }
}

/// Asks for the content of one file. Shared contract with Android.
nonisolated struct FileDownloadRequest: Codable, Equatable, Sendable {
    /// How many the phone accepts at once. It sends them one after the other.
    static let maxOpen = 16

    /// Chosen by this Mac. Every part of the answer repeats it.
    let id: Int
    /// From the top of the shared storage, such as `DCIM/Camera/IMG_1.jpg`.
    let path: String
    /// How many bytes this Mac has already, from an earlier attempt.
    let offset: Int64
    /// `true` if someone is waiting to see it: it is sent next to the other
    /// files instead of after them. An older phone ignores this.
    let urgent: Bool?

    init(id: Int, path: String, offset: Int64, urgent: Bool? = nil) {
        (self.id, self.path, self.offset, self.urgent) = (id, path, offset, urgent)
    }
}

/// The first part of a file. The bytes from the request's offset to `size`
/// follow.
nonisolated struct FileStart: Codable, Equatable, Sendable {
    let id: Int
    /// Of the whole file, in bytes.
    let size: Int64
    /// Unix seconds. With `size`, it tells whether an earlier part still fits.
    let modified: Int64
}

/// The next bytes of a file. Not JSON: id (4 bytes, big-endian) || bytes.
nonisolated struct FileData: Equatable, Sendable {
    let id: Int
    /// At least one. A slice, so its indices don't start at 0.
    let bytes: Data
}

/// Instead of the rest of a file, or of all of it.
nonisolated struct FileDownloadFailure: Codable, Equatable, Sendable {
    nonisolated enum Reason: String, Codable, Sendable {
        case noAccess
        case notFound
        case unreadable
        /// The file changed while it was sent, or is shorter than what this
        /// Mac has already.
        case changed
    }

    let id: Int
    let reason: Reason

    init(id: Int, reason: Reason) {
        (self.id, self.reason) = (id, reason)
    }

    /// A newer phone may know more reasons.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(Int.self, forKey: .id)
        reason = Reason(rawValue: try values.decode(String.self, forKey: .reason)) ?? .unreadable
    }
}

/// What is known about one file or folder of a phone, without its content.
/// Private to its user: never log or store it.
nonisolated struct FileEntry: Codable, Equatable, Sendable {
    nonisolated enum Kind: String, Codable, Sendable {
        case folder
        case file
    }

    /// Exactly as stored on the phone: it is a part of the path to a folder.
    /// Show `displayName` instead.
    let name: String
    let kind: Kind
    /// Unix seconds.
    let modified: Int64
    /// In bytes. Only for files.
    let size: Int64?
    /// The MIME type, if the phone knows it. Only for files.
    let type: String?
    /// How many files and folders are directly in it. Only for folders that
    /// can be read.
    let items: Int?

    init(name: String, kind: Kind, modified: Int64, size: Int64? = nil, type: String? = nil, items: Int? = nil) {
        (self.name, self.kind, self.modified, self.size, self.type, self.items) = (name, kind, modified, size, type, items)
    }

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        // A name has at most 255 bytes, and up to three times as many if it wasn't UTF-8.
        (1...765).contains(name.utf8.count) && name != "." && name != ".." && !name.utf8.contains(UInt8(ascii: "/"))
            && modified >= 0
            && (size ?? 0) >= 0
            && (items ?? 0) >= 0
            && (type?.utf8.count ?? 0) <= 255
    }
}

extension FileEntry: Identifiable {
    /// The bytes of the name, because Swift takes two spellings of "é" for the
    /// same text, and Android for two files.
    nonisolated var id: Data { Data(name.utf8) }
}

extension FileEntry {
    nonisolated var isFolder: Bool { kind == .folder }

    /// The name without characters that would break the line, or show it in
    /// another order: a program must not look like a picture.
    nonisolated var displayName: String {
        String(String.UnicodeScalarView(name.unicodeScalars.map { scalar in
            let changesDirection = (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
            let isControl = scalar.properties.generalCategory == .control || (0x2028...0x2029).contains(scalar.value)
            return changesDirection || isControl ? "\u{FFFD}" : scalar
        }))
    }
}
