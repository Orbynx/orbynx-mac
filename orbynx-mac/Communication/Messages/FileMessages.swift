import Foundation
import OrbynxProtocol

nonisolated extension FileListRequest {
    init(id: Int32, path: String, page: PageRequest) {
        self.init()
        (self.id, self.path, self.page) = (id, path, page)
    }
}

nonisolated extension FileList {
    var page: Page<FileEntry> { Page(items: items, next: hasNext ? next : nil, total: Int(total)) }

    var isValid: Bool { page.isValid && items.allSatisfy(\.isValid) }
}

nonisolated extension FileDownloadRequest {
    /// How many a device accepts at once.
    static let maxOpen = 16

    init(id: Int32, path: String, offset: Int64, urgent: Bool = false) {
        self.init()
        (self.id, self.path, self.offset, self.urgent) = (id, path, offset, urgent)
    }
}

nonisolated extension FileData {
    /// How much this Mac sends at once. A message has room for 65,500 bytes, but
    /// whole disk blocks are read faster.
    static let chunkLength = 61_440
}

nonisolated extension CancelDownload {
    init(id: Int32) {
        self.init()
        self.id = id
    }
}

// The answers. Either device can ask the other for its files.

nonisolated extension FileList {
    init(id: Int32, page: Page<FileEntry>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(clamping: page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension FileListFailure {
    init(id: Int32, reason: Reason) {
        self.init()
        (self.id, self.reason) = (id, reason)
    }
}

nonisolated extension FileStart {
    init(id: Int32, size: Int64, modified: Int64) {
        self.init()
        (self.id, self.size, self.modified) = (id, size, modified)
    }
}

nonisolated extension FileData {
    init(id: Int32, content: Data) {
        self.init()
        (self.id, self.content) = (id, content)
    }
}

nonisolated extension FileEnd {
    init(id: Int32) {
        self.init()
        self.id = id
    }
}

nonisolated extension FileDownloadFailure {
    init(id: Int32, reason: Reason) {
        self.init()
        (self.id, self.reason) = (id, reason)
    }
}

/// What is known about one file or folder of a device, without its content.
/// Private to its user: never log or store it.
nonisolated extension FileEntry {
    init(name: String, kind: Kind, modified: Int64, size: Int64? = nil, type: String? = nil, items: Int32? = nil) {
        self.init()
        (self.name, self.kind, self.modified) = (name, kind, modified)
        if let size { self.size = size }
        if let type { self.type = type }
        if let items { self.items = items }
    }

    var sizeOrNil: Int64? { hasSize ? size : nil }
    var typeOrNil: String? { hasType ? type : nil }
    /// How many files and folders are directly in it. `nil` for files, and for
    /// folders that can't be read.
    var itemsOrNil: Int? { hasItems ? Int(items) : nil }

    /// The phone is trusted, but its messages are still input from the network.
    var isValid: Bool {
        // A name has at most 255 bytes, and up to three times as many if it wasn't UTF-8.
        (1...765).contains(name.utf8.count) && name != "." && name != ".." && !name.utf8.contains(UInt8(ascii: "/"))
            && (kind == .folder || kind == .file)
            && modified >= 0
            && size >= 0
            && items >= 0
            && type.utf8.count <= 255
    }

    var isFolder: Bool { kind == .folder }

    /// The name without characters that would break the line, or show it in
    /// another order: a program must not look like a picture. Show this, but
    /// send `name` back, which is a part of the path to a folder.
    var displayName: String {
        String(String.UnicodeScalarView(name.unicodeScalars.map { scalar in
            let changesDirection = (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
            let isControl = scalar.properties.generalCategory == .control || (0x2028...0x2029).contains(scalar.value)
            return changesDirection || isControl ? "\u{FFFD}" : scalar
        }))
    }
}

nonisolated extension FileEntry: @retroactive Identifiable {
    /// The bytes of the name, because Swift takes two spellings of "é" for the
    /// same text, and Android for two files.
    public var id: Data { Data(name.utf8) }
}
