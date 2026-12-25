import Foundation
import OrbynxProtocol

extension FileEntry {
    /// Such as "PDF document" or "Folder".
    var kindTitle: String { isFolder ? "Folder" : FileCategory(name: name, type: typeOrNil).title }

    var modifiedDate: Date { Date(timeIntervalSince1970: TimeInterval(modified)) }

    /// Such as "4.8 MB" or "12 items". `nil` if the phone doesn't know it.
    var sizeText: String? {
        isFolder ? itemsOrNil.map { $0 == 1 ? "1 item" : "\($0.formatted()) items" } : sizeOrNil?.fileSizeText
    }

    /// What a card says below the name.
    var summary: String {
        [sizeText, modifiedDate.formatted(.dateTime.day().month(.abbreviated).year())].compactMap(\.self).joined(separator: " · ")
    }
}

extension [FileEntry] {
    /// Such as "3 selected" and "24 MB". Folders have no known size.
    var selectionText: (count: String, size: String?) {
        let files = filter { !$0.isFolder }
        let folders = count - files.count
        // The sum of untrusted numbers can be too large.
        let bytes = files.reduce(Int64(0)) { sum, file in
            let (result, isTooLarge) = sum.addingReportingOverflow(file.size)
            return isTooLarge ? .max : result
        }
        let parts = [
            files.isEmpty ? nil : bytes.fileSizeText,
            folders == 0 ? nil : folders == 1 ? "1 folder" : "\(folders.formatted()) folders",
        ].compactMap(\.self)
        return ("\(count.formatted()) selected", parts.isEmpty ? nil : parts.joined(separator: " + "))
    }
}

extension Int64 {
    var fileSizeText: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }
}
