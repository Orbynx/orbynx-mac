import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("FileMessages")
struct FileMessagesTests {
    private func file(_ name: String = "a", modified: Int64 = 1, size: Int64? = nil, type: String? = nil, items: Int32? = nil) -> FileEntry {
        .init(name: name, kind: .file, modified: modified, size: size, type: type, items: items)
    }

    @Test func entriesOutsideTheContractAreInvalid() {
        #expect(file(String(repeating: "é", count: 127), size: .max, type: "image/jpeg", items: .max).isValid)
        for entry in [
            file(""), file("."), file(".."), file("a/b"), file("/"), file(String(repeating: "a", count: 766)),
            file(modified: -1), file(size: -1), file(items: -1), file(type: String(repeating: "a", count: 256)),
        ] {
            #expect(!entry.isValid, "\(entry)")
            #expect(!FileList(id: 1, page: .init(items: [file(), entry], total: 2)).isValid)
        }
    }

    @Test func pagesOutsideTheContractAreInvalid() {
        let full = (0..<PageRequest.maxLimit).map { file("\($0)") }
        #expect(Page(items: full, next: "x", total: 1000).isValid)
        #expect(Page<FileEntry>(items: [], total: 0).isValid)
        #expect(!Page(items: full + [file()], total: 1000).isValid, "too many")
        #expect(!Page(items: full, total: 5).isValid, "more than there are")
        #expect(!Page<FileEntry>(items: [], next: "x", total: 5).isValid, "it would never end")
    }

    @Test func hidesCharactersThatWouldMislead() {
        #expect(file("photo\u{202E}gnp.apk\n").displayName == "photo\u{FFFD}gnp.apk\u{FFFD}")
        for name in ["Ünïcödé 日本.txt", "👩‍👩‍👧.jpg", "تقرير.pdf"] { #expect(file(name).displayName == name) }
    }

    /// Swift takes these for the same text, but on the phone they are two files.
    @Test func twoSpellingsAreTwoFiles() {
        #expect("\u{E9}" == "e\u{301}")
        #expect(file("\u{E9}").id != file("e\u{301}").id)
    }
}
