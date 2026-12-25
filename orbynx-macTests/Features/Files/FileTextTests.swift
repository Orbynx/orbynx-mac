import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("File texts")
struct FileTextTests {
    private func file(_ name: String, size: Int64? = nil, type: String? = nil) -> FileEntry {
        .init(name: name, kind: .file, modified: 1, size: size, type: type)
    }

    @Test(arguments: [
        ("a.JPG", nil, .image), ("a", "image/x-new", .image), ("a.bin", "video/x-new", .video), ("song.mp3", "audio/mpeg", .audio),
        ("a.pdf", nil, .pdf), ("a.docx", nil, .document), ("a.csv", "text/csv", .spreadsheet), ("a.key", nil, .presentation),
        ("a.new", "text/x-new", .text), ("a.html", "text/html", .code), ("a.tar.gz", nil, .archive),
        ("a.apk", "application/vnd.android.package-archive", .app), ("jpg", nil, .other), (".jpg", nil, .other), ("a.", nil, .other),
    ] as [(String, String?, FileCategory)])
    func recognizesTypes(name: String, type: String?, category: FileCategory) {
        #expect(FileCategory(name: name, type: type) == category)
    }

    @Test func describesASelection() {
        let folder = FileEntry(name: "f", kind: .folder, modified: 1, items: 3)
        #expect([folder].selectionText == ("1 selected", "1 folder"))
        #expect([folder, folder].selectionText == ("2 selected", "2 folders"))
        #expect([file("a", size: 2_000_000), file("b", size: 500_000), folder].selectionText == ("3 selected", "\(Int64(2_500_000).fileSizeText) + 1 folder"))
        #expect([file("a", size: .max), file("b", size: .max)].selectionText.size == Int64.max.fileSizeText, "no overflow")
    }

    @Test func countsItems() {
        #expect(FileEntry(name: "f", kind: .folder, modified: 1, items: 1).sizeText == "1 item")
        #expect(FileEntry(name: "f", kind: .folder, modified: 1, items: 0).sizeText == "0 items")
        #expect(FileEntry(name: "f", kind: .folder, modified: 1).sizeText == nil)
    }
}
