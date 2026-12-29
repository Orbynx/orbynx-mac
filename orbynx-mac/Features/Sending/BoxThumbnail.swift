import OrbynxProtocol
import QuickLookThumbnailing
import SwiftUI

extension BoxFile {
    /// For the drawn icons, and for a name that is safe to show.
    var entry: FileEntry { FileEntry(name: name, kind: isFolder ? .folder : .file, modified: 0, size: size, type: type) }
}

/// A small picture of what is in a file, or its icon. macOS makes it.
struct BoxThumbnail: View {
    let file: BoxFile
    let size: CGFloat
    @State private var picture: NSImage?
    @Environment(\.displayScale) private var scale

    var body: some View {
        Group {
            if let picture {
                Image(nsImage: picture)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    .padding(2)
                    .transition(.opacity)
            } else {
                FileIcon(entry: file.entry, size: size - 4)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: file.id) {
            guard !file.isFolder else { return }
            let request = QLThumbnailGenerator.Request(
                fileAt: file.url, size: CGSize(width: size, height: size), scale: scale, representationTypes: .thumbnail
            )
            let made = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
            withAnimation(.easeOut(duration: 0.15)) { picture = made }
        }
    }
}
