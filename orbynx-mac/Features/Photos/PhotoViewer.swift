import OrbynxProtocol
import SwiftUI

/// One photo that fills the page. It shows the thumbnail at once, and the whole
/// photo when it is here.
struct PhotoViewer: View {
    let photo: Photo
    let library: PhotoLibrary
    let isConnected: Bool
    let downloads: DownloadManager
    let location: DownloadLocation
    var onShow: (Photo) -> Void
    var onDownload: () -> Void
    var onClose: () -> Void

    /// With its photo: another one can be on the screen already.
    @State private var loaded: (photo: Photo, image: CGImage)?
    @State private var failure: FileTransferError?
    @State private var showsDownloads = false

    private struct Load: Hashable {
        let photo: Photo
        let isConnected: Bool
    }

    private var original: CGImage? { loaded?.photo == photo ? loaded?.image : library.pictures.original(of: photo) }

    var body: some View {
        VStack(spacing: 0) {
            bar.padding(.horizontal, 24).padding(.vertical, 16)
            ZStack {
                if let image = original ?? library.pictures.thumbnail(of: photo) {
                    ZoomableImage(image: image).id(photo.id)
                } else if failure == nil {
                    ProgressView().controlSize(.large)
                } else {
                    Image(systemName: "photo").font(.system(size: 44)).foregroundStyle(Theme.tertiaryInk)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Photo, \(photo.dateText)")
            .accessibilityAddTraits(.isImage)
            .overlay {
                HStack {
                    step(-1, "chevron.left", "Newer photo", .leftArrow)
                    Spacer()
                    step(1, "chevron.right", "Older photo", .rightArrow)
                }
                .padding(.horizontal, 16)
            }
            footer.padding(.horizontal, 24).padding(.vertical, 14)
        }
        .background { Backdrop().ignoresSafeArea() }
        .task(id: Load(photo: photo, isConnected: isConnected)) { await load() }
    }

    private func load() async {
        failure = nil
        guard library.pictures.original(of: photo) == nil else { return }
        // Not for each photo that the user only passes.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        do {
            let image = try await library.pictures.loadOriginal(of: photo)
            if !Task.isCancelled { loaded = (photo, image) }
        } catch {
            if !Task.isCancelled { failure = error }
        }
    }

    private var bar: some View {
        HStack(spacing: 14) {
            RoundButton(symbol: "xmark", label: "Back to the album", isEnabled: true, action: onClose)
                .keyboardShortcut(.cancelAction)
            VStack(alignment: .leading, spacing: 3) {
                Text(photo.dateText)
                    .font(Theme.title)
                    .foregroundStyle(Theme.ink)
                if let index = library.photos.firstIndex(where: { $0.id == photo.id }) {
                    Text("\((index + 1).formatted()) of \(library.total.formatted())")
                        .font(Theme.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryInk)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 12)
            DownloadsButton(downloads: downloads, location: location, isOpen: $showsDownloads)
            Button {
                onDownload()
                showsDownloads = true
            } label: {
                Label("Download", systemImage: "arrow.down")
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut("s", modifiers: .command)
            .help("Save on this Mac")
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let failure {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                Text("Only a preview: \(failure.localizedDescription)")
            } else {
                Text(verbatim: photo.detailText).truncationMode(.middle).textSelection(.enabled)
                if original == nil { ProgressView().controlSize(.mini) }
            }
        }
        .font(Theme.caption)
        .foregroundStyle(Theme.secondaryInk)
        .lineLimit(1)
        .frame(height: 18)
    }

    private func step(_ distance: Int, _ symbol: String, _ label: String, _ key: KeyEquivalent) -> some View {
        RoundButton(symbol: symbol, label: label, isEnabled: canStep(distance)) {
            if let next = library.photo(distance, after: photo) { onShow(next) }
        }
        .keyboardShortcut(key, modifiers: [])
    }

    /// Also at the end of what is loaded: asking for the next one loads it, or
    /// tries again if that failed.
    private func canStep(_ distance: Int) -> Bool {
        (distance > 0 && library.hasMore) || (distance < 0 ? library.photos.first : library.photos.last)?.id != photo.id
    }
}
