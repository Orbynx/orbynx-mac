import SwiftUI

/// What a file is, for its icon and its description.
nonisolated enum FileCategory: CaseIterable, Sendable {
    case image, video, audio, pdf, document, spreadsheet, presentation, text, code, archive, app, other

    /// By the phone's MIME type. The extension decides where that is missing
    /// or says too little.
    init(name: String, type: String?) {
        let type = type?.lowercased() ?? ""
        if let known = Self.byExtension[Self.fileExtension(of: name)] {
            self = known
        } else if type.hasPrefix("image/") {
            self = .image
        } else if type.hasPrefix("video/") {
            self = .video
        } else if type.hasPrefix("audio/") {
            self = .audio
        } else if type.hasPrefix("text/") {
            self = .text
        } else {
            self = .other
        }
    }

    /// Lowercase, or empty.
    static func fileExtension(of name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return "" }
        return name[name.index(after: dot)...].lowercased()
    }

    private static let byExtension: [String: FileCategory] = {
        let extensions: [FileCategory: String] = [
            .image: "jpg jpeg png gif webp heic heif bmp svg tif tiff dng raw avif",
            .video: "mp4 mkv mov avi webm 3gp m4v mpg mpeg",
            .audio: "mp3 m4a aac wav flac ogg opus amr wma mid midi",
            .pdf: "pdf",
            .document: "doc docx odt rtf pages epub mobi",
            .spreadsheet: "xls xlsx ods csv tsv numbers",
            .presentation: "ppt pptx odp key",
            .text: "txt md log",
            .code: "html htm css js ts json xml yml yaml kt java swift py c cpp h sh sql",
            .archive: "zip rar 7z tar gz bz2 xz tgz jar",
            .app: "apk apks xapk aab",
        ]
        return Dictionary(uniqueKeysWithValues: extensions.flatMap { category, names in names.split(separator: " ").map { (String($0), category) } })
    }()

    var title: String {
        switch self {
        case .image: "Image"
        case .video: "Video"
        case .audio: "Audio"
        case .pdf: "PDF document"
        case .document: "Document"
        case .spreadsheet: "Spreadsheet"
        case .presentation: "Presentation"
        case .text: "Text"
        case .code: "Code"
        case .archive: "Archive"
        case .app: "Android app"
        case .other: "File"
        }
    }

    var symbol: String {
        switch self {
        case .image: "photo.fill"
        case .video: "play.fill"
        case .audio: "music.note"
        case .pdf: "book.closed.fill"
        case .document: "text.alignleft"
        case .spreadsheet: "tablecells.fill"
        case .presentation: "chart.bar.fill"
        case .text: "text.quote"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .archive: "shippingbox.fill"
        case .app: "square.grid.2x2.fill"
        case .other: "doc.fill"
        }
    }

    /// The same in every theme, like the status colors, so a type is always
    /// recognized by its color.
    var color: Color {
        switch self {
        case .image: Color(hex: 0x0E9F8E)
        case .video: Color(hex: 0x7C4DDB)
        case .audio: Color(hex: 0xD9468B)
        case .pdf: Color(hex: 0xD5413C)
        case .document: Color(hex: 0x2F6FDE)
        case .spreadsheet: Color(hex: 0x1E9150)
        case .presentation: Color(hex: 0xDB6A1F)
        case .text: Color(hex: 0x64748B)
        case .code: Color(hex: 0x3F4C9A)
        case .archive: Color(hex: 0xB07D18)
        case .app: Color(hex: 0x4E9A2E)
        case .other: Color(hex: 0x7A7F8C)
        }
    }
}
