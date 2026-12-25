import Foundation
import Testing
@testable import orbynx_mac

@Suite("PhotoMessages")
struct PhotoMessagesTests {
    private func photo(
        id: String = "1", _ path: String = "DCIM/a.jpg", taken: Int64 = 1, size: Int64 = 1, type: String? = nil, width: Int? = nil, height: Int? = nil
    ) -> Photo {
        .init(id: id, path: path, taken: taken, size: size, type: type, width: width, height: height)
    }

    @Test func photosOutsideTheContractAreInvalid() {
        #expect(photo("a.jpg").isValid)
        #expect(photo(id: String(repeating: "1", count: 64), taken: 253_402_300_799, size: .max, type: "image/heic", width: 100_000, height: 1).isValid)
        for photo in [
            photo(id: ""), photo(id: String(repeating: "1", count: 65)), photo(""), photo("/a.jpg"), photo("DCIM/"), photo("DCIM//a.jpg"),
            photo("../a.jpg"), photo("DCIM/./a.jpg"), photo(String(repeating: "a", count: 766)), photo(String(repeating: "a/", count: 2100) + "a"),
            photo(taken: -1), photo(taken: .max), photo(size: -1), photo(type: String(repeating: "a", count: 256)), photo(width: 0), photo(height: 100_001),
        ] {
            #expect(!photo.isValid, "\(photo)")
            #expect(!PhotoList(id: 1, page: .init(items: [photo], total: 1)).isValid)
        }
    }

    @Test func albumsOutsideTheContractAreInvalid() {
        func album(id: String = "DCIM/Trips", name: String = "Trips", count: Int = 1, cover: Photo? = nil) -> PhotoAlbum {
            .init(id: id, name: name, kind: .folder, count: count, cover: cover)
        }
        #expect(album().isValid && album(id: "/recents", count: 0, cover: photo()).isValid)
        for album in [
            album(id: ""), album(id: String(repeating: "a", count: 4097)), album(name: ""), album(name: "a/b"),
            album(name: String(repeating: "a", count: 766)), album(count: -1), album(cover: photo("../a.jpg")),
        ] {
            #expect(!album.isValid, "\(album)")
            #expect(!AlbumList(id: 1, page: .init(items: [album], total: 1)).isValid)
        }
        #expect(album(name: "a\u{202E}b\n").displayName == "a\u{FFFD}b\u{FFFD}")
    }

    @Test func aNewerPhoneCanHaveMoreKindsOfAlbums() throws {
        let json = #"{"id":"/people","name":"People","kind":"people","count":2,"later":1}"#
        #expect(try JSONDecoder().decode(PhotoAlbum.self, from: Data(json.utf8)) == .init(id: "/people", name: "People", kind: .folder, count: 2))
    }

    @Test func aPhotoIsDownloadedLikeAFile() {
        let photo = photo("DCIM/Trip to Rome/IMG 1.jpg", taken: 7, size: 5, type: "image/jpeg")
        #expect(photo.folders == ["DCIM", "Trip to Rome"])
        #expect(photo.file == FileEntry(name: "IMG 1.jpg", kind: .file, modified: 7, size: 5, type: "image/jpeg"))
        #expect(self.photo("a.jpg").folders.isEmpty)
        // For Swift, a slash with an accent is another character. For Android it is still a slash.
        #expect(self.photo("a/\u{301}b.jpg").folders == ["a"])
    }
}
