import Foundation
import OrbynxProtocol

nonisolated extension AlbumListRequest {
    init(id: Int32, page: PageRequest) {
        self.init()
        (self.id, self.page) = (id, page)
    }
}

nonisolated extension AlbumList {
    var page: Page<PhotoAlbum> { Page(items: items, next: hasNext ? next : nil, total: Int(total)) }

    var isValid: Bool { page.isValid && items.allSatisfy(\.isValid) }
}

nonisolated extension PhotoAlbum: @retroactive Identifiable {}

/// Some of a phone's photos. One photo can be in several. Private to the
/// phone's user: never log or store it.
nonisolated extension PhotoAlbum {
    /// The newest photo. `nil` if it has none.
    var coverOrNil: Photo? { hasCover ? cover : nil }

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        (1...4096).contains(id.utf8.count) && folder.isValid && count >= 0 && coverOrNil?.isValid ?? true
    }

    var displayName: String { folder.displayName }

    /// Its name follows the same rules.
    private var folder: FileEntry { FileEntry(name: name, kind: .folder, modified: 0) }
}

nonisolated extension PhotoListRequest {
    /// - Parameter album: `PhotoAlbum.id`. `nil` for all photos.
    init(id: Int32, page: PageRequest, album: String? = nil) {
        self.init()
        (self.id, self.page) = (id, page)
        if let album { self.album = album }
    }
}

nonisolated extension PhotoList {
    var page: Page<Photo> { Page(items: items, next: hasNext ? next : nil, total: Int(total)) }

    var isValid: Bool { page.isValid && items.allSatisfy(\.isValid) }
}

nonisolated extension Photo: @retroactive Identifiable {}

/// What is known about one photo of a phone, without its content. Private to
/// its user: never log or store it.
nonisolated extension Photo {
    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        (1...64).contains(id.utf8.count)
            && path.utf8.count <= 4096 && names.allSatisfy { FileEntry(name: $0, kind: .folder, modified: 0).isValid }
            && (0...253_402_300_799).contains(taken) // Until the year 9999.
            && file.isValid
            && (1...100_000).contains(hasWidth ? width : 1) && (1...100_000).contains(hasHeight ? height : 1)
    }

    /// The names of the folders it is in.
    var folders: [String] { names.dropLast() }

    /// The same photo for everything that works with files.
    var file: FileEntry {
        FileEntry(name: names.last ?? "", kind: .file, modified: taken, size: size, type: hasType ? type : nil)
    }

    /// By bytes: a "/" that carries an accent is a part of a character for Swift.
    private var names: [String] {
        path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }
}

nonisolated extension ThumbnailRequest {
    /// How many the phone accepts at once.
    static let maxOpen = 16

    /// - Parameter photo: `Photo.id`.
    init(id: Int32, photo: String) {
        self.init()
        (self.id, self.photo) = (id, photo)
    }
}
