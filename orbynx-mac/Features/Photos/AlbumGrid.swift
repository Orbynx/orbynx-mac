import OrbynxProtocol
import SwiftUI

/// The albums of a phone, or why there are none.
struct AlbumGrid: View {
    let browser: AlbumBrowser
    let deviceName: String
    let isConnected: Bool
    var onOpen: (PhotoAlbum) -> Void
    @State private var position: ScrollPosition

    init(browser: AlbumBrowser, deviceName: String, isConnected: Bool, onOpen: @escaping (PhotoAlbum) -> Void) {
        (self.browser, self.deviceName, self.isConnected, self.onOpen) = (browser, deviceName, isConnected, onOpen)
        _position = State(initialValue: ScrollPosition(y: browser.scrollOffset))
    }

    private let columns = [GridItem(.adaptive(minimum: 160, maximum: 230), spacing: 18, alignment: .top)]

    var body: some View {
        PhotoStatusView(status: browser.status, deviceName: deviceName, onTryAgain: browser.reload) {
            if browser.albums.allSatisfy({ $0.count == 0 }) {
                PageMessage(symbol: "photo", title: "No photos yet", detail: "Photos that you take or save on \(deviceName) appear here.")
            } else {
                albums
            }
        }
    }

    private var albums: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                ForEach(browser.albums) { album in
                    AlbumTile(album: album, pictures: browser.pictures, isConnected: isConnected) { onOpen(album) }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 32)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: Double.self) { geometry in
            (geometry.contentOffset.y + geometry.contentInsets.top).rounded()
        } action: { _, offset in
            browser.scrollOffset = offset
        }
    }
}

/// One album: its newest photo, its name and how many photos it has.
private struct AlbumTile: View {
    let album: PhotoAlbum
    let pictures: PhotoPictures
    let isConnected: Bool
    var onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 9) {
                PhotoThumbnail(photo: album.coverOrNil, pictures: pictures, isConnected: isConnected, symbol: album.kind.symbol, isZoomed: hovering)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(Theme.hairline))
                    .shadow(color: Theme.shadow(hovering ? 0.12 : 0.05), radius: hovering ? 12 : 6, y: hovering ? 5 : 2)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if album.kind != .folder {
                            Image(systemName: album.kind.symbol)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        Text(verbatim: album.displayName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .truncationMode(.middle)
                    }
                    Text(album.count.formatted())
                        .font(Theme.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryInk)
                }
                .lineLimit(1)
                .padding(.horizontal, 3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.18), value: hovering)
        .onHover { hovering = $0 }
        // Two folders can have the same name.
        .help(Text(verbatim: album.kind == .folder ? album.location ?? album.displayName : album.displayName))
        .accessibilityLabel("\(album.displayName), \(Int(album.count).photosText)")
        .accessibilityHint("Opens the album")
    }
}
