import Foundation

/// Asks for the phone's albums. Shared contract with Android.
nonisolated struct AlbumListRequest: Codable, Equatable, Sendable {
    /// Chosen by this Mac, from the same numbers as `FileListRequest.id`. The
    /// answer repeats it.
    let id: Int
    let page: PageRequest
}

/// The answer to an `AlbumListRequest`, in the order to show them. The other
/// one is a `FileListFailure`.
nonisolated struct AlbumList: Codable, Equatable, Sendable {
    let id: Int
    let page: Page<PhotoAlbum>

    var isValid: Bool { page.isValid && page.items.allSatisfy(\.isValid) }
}

/// Some of a phone's photos. One photo can be in several. Private to the
/// phone's user: never log or store it.
nonisolated struct PhotoAlbum: Codable, Equatable, Identifiable, Sendable {
    nonisolated enum Kind: String, Codable, Sendable {
        /// All photos.
        case recents
        case camera
        case favorites
        case screenshots
        /// Any other folder with photos.
        case folder
    }

    /// For `PhotoListRequest.album`. Only the phone knows what it means.
    let id: String
    /// Often the name of a folder. Show `displayName` instead.
    let name: String
    let kind: Kind
    /// How many photos it has.
    let count: Int
    /// The newest photo. `nil` if it has none.
    let cover: Photo?

    init(id: String, name: String, kind: Kind, count: Int, cover: Photo? = nil) {
        (self.id, self.name, self.kind, self.count, self.cover) = (id, name, kind, count, cover)
    }

    /// A newer phone may know more kinds.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        kind = Kind(rawValue: try values.decode(String.self, forKey: .kind)) ?? .folder
        count = try values.decode(Int.self, forKey: .count)
        cover = try values.decodeIfPresent(Photo.self, forKey: .cover)
    }

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        (1...4096).contains(id.utf8.count) && folder.isValid && count >= 0 && cover?.isValid ?? true
    }

    var displayName: String { folder.displayName }

    /// Its name follows the same rules.
    private var folder: FileEntry { FileEntry(name: name, kind: .folder, modified: 0) }
}

/// Asks for the photos of one album, the newest first. Shared contract with
/// Android.
nonisolated struct PhotoListRequest: Codable, Equatable, Sendable {
    /// Chosen by this Mac, from the same numbers as `FileListRequest.id`. The
    /// answer repeats it.
    let id: Int
    let page: PageRequest
    /// `PhotoAlbum.id`. `nil` for all photos.
    let album: String?

    init(id: Int, page: PageRequest, album: String? = nil) {
        (self.id, self.page, self.album) = (id, page, album)
    }
}

/// The answer to a `PhotoListRequest`. The other one is a `FileListFailure`.
nonisolated struct PhotoList: Codable, Equatable, Sendable {
    let id: Int
    let page: Page<Photo>

    var isValid: Bool { page.isValid && page.items.allSatisfy(\.isValid) }
}

/// What is known about one photo of a phone, without its content. Private to
/// its user: never log or store it.
nonisolated struct Photo: Codable, Hashable, Identifiable, Sendable {
    /// For its thumbnail. Only the phone knows what it means.
    let id: String
    /// From the top of the shared storage, such as `DCIM/Camera/IMG_1.jpg`. It
    /// is downloaded like any file.
    let path: String
    /// Unix seconds. When it was saved, if the camera left no time in it.
    let taken: Int64
    /// In bytes.
    let size: Int64
    /// The MIME type, if the phone knows it.
    let type: String?
    /// In pixels, as it is shown. `nil` if the phone doesn't know it, like `height`.
    let width: Int?
    let height: Int?

    init(id: String, path: String, taken: Int64, size: Int64, type: String? = nil, width: Int? = nil, height: Int? = nil) {
        (self.id, self.path, self.taken, self.size, self.type, self.width, self.height) = (id, path, taken, size, type, width, height)
    }

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        (1...64).contains(id.utf8.count)
            && path.utf8.count <= 4096 && names.allSatisfy { FileEntry(name: $0, kind: .folder, modified: 0).isValid }
            && (0...253_402_300_799).contains(taken) // Until the year 9999.
            && file.isValid
            && (1...100_000).contains(width ?? 1) && (1...100_000).contains(height ?? 1)
    }

    /// The names of the folders it is in.
    var folders: [String] { names.dropLast() }

    /// The same photo for everything that works with files.
    var file: FileEntry {
        FileEntry(name: names.last ?? "", kind: .file, modified: taken, size: size, type: type)
    }

    /// By bytes: a "/" that carries an accent is a part of a character for Swift.
    private var names: [String] {
        path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// Asks for a small picture of a photo. Shared contract with Android.
nonisolated struct ThumbnailRequest: Codable, Equatable, Sendable {
    /// How many the phone accepts at once.
    static let maxOpen = 16

    /// Chosen by this Mac. The answer repeats it.
    let id: Int
    /// `Photo.id`.
    let photo: String
}

/// The answer to a `ThumbnailRequest`. Not JSON: id (4 bytes, big-endian) || JPEG.
nonisolated struct Thumbnail: Equatable, Sendable {
    let id: Int
    /// Empty if there is none, such as for a photo that is gone.
    let jpeg: Data
}
