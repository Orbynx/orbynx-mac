import OrbynxProtocol
import SwiftUI

/// Everything the phone told about one file or folder. Shown in a popover.
struct FileInfoView: View {
    let entry: FileEntry
    /// The names of the folders it is in.
    let path: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                FileIcon(entry: entry, isAtTop: path.isEmpty, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.displayName)
                        .font(Theme.title)
                        .foregroundStyle(Theme.ink)
                        .lineLimit(4)
                        .textSelection(.enabled)
                    Text(entry.kindTitle)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondaryInk)
                }
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 10) {
                if entry.isFolder {
                    row("Contains", entry.sizeText ?? "Not readable")
                } else {
                    row("Size", size)
                    row("Type", entry.typeOrNil ?? "Unknown")
                }
                row("Modified", entry.modifiedDate.formatted(date: .long, time: .shortened))
                row("Location", (["Internal storage"] + path).joined(separator: " › "))
            }
        }
        .padding(20)
        .frame(width: 330, alignment: .leading)
        .background(Theme.surface)
    }

    private var size: String {
        guard let size = entry.sizeOrNil else { return "Unknown" }
        return size < 1000 ? "\(size) bytes" : "\(size.fileSizeText) (\(size.formatted()) bytes)"
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryInk)
            Text(value)
                .font(Theme.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}
