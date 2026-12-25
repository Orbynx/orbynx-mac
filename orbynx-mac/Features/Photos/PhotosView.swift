import OrbynxProtocol
import SwiftUI

/// The Photos page of one linked device: look through its albums and the photos
/// in them, open one, and download them.
struct PhotosView: View {
    let device: LinkedDevice
    let browser: AlbumBrowser
    let downloads: DownloadManager
    var location = DownloadLocation.shared

    @State private var appeared = false
    @State private var showsDownloads = false
    /// The photo that fills the page.
    @State private var openPhoto: Photo?

    /// Of the album that the user is in.
    private var library: PhotoLibrary? { browser.library }
    private var isConnected: Bool { device.status == .connected }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 6)
                    .entrance(appeared, delay: 0)
                PageSlider(id: browser.openAlbum?.id, isForward: browser.openAlbum != nil) {
                    page.disabled(openPhoto != nil).accessibilityHidden(openPhoto != nil)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .entrance(appeared, delay: 0.08)
            }
            .overlay(alignment: .bottom) {
                if let library, !library.selection.isEmpty, openPhoto == nil {
                    SelectionBar(
                        entries: library.selectedPhotos.map(\.file),
                        onDownload: {
                            download(library.selectedPhotos)
                            library.clearSelection()
                            showsDownloads = true
                        },
                        onClear: library.clearSelection
                    )
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.82), value: library?.selection.isEmpty)
            // Its shortcuts must not work behind the open photo.
            .disabled(openPhoto != nil)
            .accessibilityHidden(openPhoto != nil)

            if let photo = openPhoto, let library {
                PhotoViewer(
                    photo: photo, library: library, isConnected: isConnected, downloads: downloads, location: location,
                    onShow: { openPhoto = $0 }, onDownload: { download([photo]) },
                    onClose: { withAnimation(Self.animation) { openPhoto = nil } }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { appeared = true }
        .onChange(of: isConnected, initial: true) { if isConnected { browser.connected() } }
    }

    private static let animation = Animation.smooth(duration: 0.28)

    /// The albums, or the photos of the open one.
    @ViewBuilder private var page: some View {
        if let album = browser.openAlbum, let library {
            PhotoGrid(album: album, library: library, deviceName: device.name, isConnected: isConnected) { photo in
                withAnimation(Self.animation) { openPhoto = photo }
            }
        } else {
            AlbumGrid(browser: browser, deviceName: device.name, isConnected: isConnected) { album in
                withAnimation(Self.animation) { browser.open(album) }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            if library != nil {
                RoundButton(symbol: "chevron.left", label: "Back to the albums", isEnabled: true) {
                    withAnimation(Self.animation) { browser.closeAlbum() }
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .padding(.trailing, 4)
                .transition(.opacity.combined(with: .offset(x: -14)))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: browser.openAlbum?.displayName ?? "Photos")
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.opacity)
                    .lineLimit(1)
                Text(subtitle)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .contentTransition(.opacity)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            RoundButton(symbol: "arrow.clockwise", label: "Refresh", isEnabled: isConnected && status != .loading) {
                if let library { library.reload() } else { browser.reload() }
            }
            .keyboardShortcut("r", modifiers: .command)
            DownloadsButton(downloads: downloads, location: location, isOpen: $showsDownloads)
            DownloadLocationMenu(location: location)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background {
            if let library { Button("Select All", action: library.selectAll).keyboardShortcut("a", modifiers: .command).hidden() }
        }
    }

    private var status: PhotoLibrary.Status { library?.status ?? browser.status }

    private var subtitle: String {
        guard status == .loaded else { return "On \(device.name)" }
        let count = library?.total.photosText ?? browser.albums.count.albumsText
        return "\(count) on \(device.name)" + (isConnected ? "" : ", last known")
    }

    /// Each can be in another folder.
    private func download(_ photos: [Photo]) {
        for photo in photos { downloads.start([photo.file], in: photo.folders, of: device, to: location) }
    }
}
