import Foundation
import OrbynxProtocol

/// The photos of one month, for a heading in the grid.
nonisolated struct PhotoMonth: Equatable, Identifiable, Sendable {
    /// Such as "2026-12".
    let id: String
    let photos: [Photo]

    /// Such as "December 2026".
    var title: String { photos.first?.takenDate.formatted(.dateTime.month(.wide).year()) ?? "" }

    /// - Parameter photos: in the order of their dates.
    static func group(_ photos: [Photo], calendar: Calendar = .current) -> [PhotoMonth] {
        photos.chunked { photo in
            let date = calendar.dateComponents([.year, .month], from: photo.takenDate)
            return "\(date.year ?? 0)-\(date.month ?? 0)"
        }
    }
}

private extension [Photo] {
    /// Neighbors with the same key become one month.
    nonisolated func chunked(by key: (Photo) -> String) -> [PhotoMonth] {
        var months: [PhotoMonth] = []
        var (current, start) = ("", startIndex)
        for index in indices {
            let next = key(self[index])
            if next != current, index > start {
                months.append(PhotoMonth(id: current, photos: Array(self[start..<index])))
                start = index
            }
            current = next
        }
        if start < endIndex { months.append(PhotoMonth(id: current, photos: Array(self[start...]))) }
        return months
    }
}

extension Photo {
    nonisolated var takenDate: Date { Date(timeIntervalSince1970: TimeInterval(taken)) }

    /// Such as "25 December 2026 at 14:03".
    nonisolated var dateText: String { takenDate.formatted(date: .long, time: .shortened) }

    /// Such as "IMG_1.jpg · 3000 × 4000 · 4.8 MB".
    var detailText: String {
        let dimensions = hasWidth && hasHeight ? ["\(width) × \(height)"] : []
        return ([file.displayName] + dimensions + [size.fileSizeText]).joined(separator: " · ")
    }
}

extension Int {
    /// Such as "1 photo" or "1,204 photos".
    var photosText: String { self == 1 ? "1 photo" : "\(formatted()) photos" }
}

extension Int {
    /// Such as "1 album" or "14 albums".
    var albumsText: String { self == 1 ? "1 album" : "\(formatted()) albums" }
}

extension PhotoAlbum {
    /// The folder of its newest photo, such as "Pictures/Trips". `nil` without one.
    var location: String? {
        coverOrNil.map { cover in cover.folders.map { FileEntry(name: $0, kind: .folder, modified: 0).displayName }.joined(separator: "/") }
    }
}

extension PhotoAlbum.Kind {
    var symbol: String {
        switch self {
        case .recents: "clock"
        case .camera: "camera"
        case .favorites: "heart"
        case .screenshots: "camera.viewfinder"
        // A newer phone may know more kinds.
        case .folder, .unspecified, .UNRECOGNIZED: "photo.on.rectangle"
        }
    }
}
