import OrbynxProtocol
import SwiftUI

/// The small picture of a photo, cut to a square. It loads itself.
struct PhotoThumbnail: View {
    /// `nil` shows only the symbol.
    let photo: Photo?
    let pictures: PhotoPictures
    let isConnected: Bool
    /// Shown if there is no picture.
    var symbol = "photo"
    let isZoomed: Bool

    @State private var image: CGImage?
    /// The phone has no thumbnail for it.
    @State private var isMissing = false

    private struct Load: Hashable {
        let photo: Photo?
        let isConnected: Bool
    }

    var body: some View {
        Rectangle()
            .fill(Theme.subtleSurface)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = image ?? photo.flatMap(pictures.thumbnail) {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFill()
                        .scaleEffect(isZoomed ? 1.04 : 1)
                        .transition(.opacity)
                } else if photo == nil || isMissing {
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(Theme.tertiaryInk)
                }
            }
            // It is cancelled when the user scrolls on, so the phone only makes what is visible.
            .task(id: Load(photo: photo, isConnected: isConnected)) {
                var loaded: CGImage?
                if let photo { loaded = await pictures.loadThumbnail(of: photo) }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) { (image, isMissing) = (loaded, loaded == nil && isConnected) }
            }
    }
}
