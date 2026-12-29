import Foundation
import Testing
import UniformTypeIdentifiers

/// macOS hands shared files to Orbynx only if its Info.plist says that it takes
/// them. The tests run inside the app, so `Bundle.main` is Orbynx.
@Suite("SharedFiles")
struct SharedFilesTests {
    private let declared = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []

    @Test(arguments: ["pdf", "jpeg", "mkv", "zip", "docx", "webloc", "no-such-type"])
    func everyFileIsTaken(ending: String) throws {
        #expect(takes(try #require(UTType(filenameExtension: ending))))
    }

    @Test func foldersAreTaken() { #expect(takes(.folder) && takes(.rtfd)) }

    /// Otherwise it would be offered under Open With for everything.
    @Test func itIsNoAppForOpeningFiles() {
        #expect(!declared.isEmpty && declared.allSatisfy { $0["LSHandlerRank"] as? String == "None" })
    }

    private func takes(_ type: UTType) -> Bool {
        declared.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }.compactMap { UTType($0) }.contains { type.conforms(to: $0) }
    }
}
