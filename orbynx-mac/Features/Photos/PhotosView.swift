import SwiftUI

/// The Photos page of one linked device: look through its photos, open one, and
/// download them.
struct PhotosView: View {
    let device: LinkedDevice
    let library: PhotoLibrary
    let downloads: DownloadManager
    var location = DownloadLocation.shared

    @State private var appeared = false
    @State private var showsDownloads = false
    /// The photo that fills the page.
    @State private var openPhoto: Photo?

    private var isConnected: Bool { device.status == .connected }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 6)
                    .entrance(appeared, delay: 0)
                PhotoGrid(library: library, deviceName: device.name, isConnected: isConnected) { photo in
                    withAnimation(Self.animation) { openPhoto = photo }
                }
                .entrance(appeared, delay: 0.08)
            }
            .overlay(alignment: .bottom) {
                if !library.selection.isEmpty, openPhoto == nil {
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
            .animation(.spring(response: 0.42, dampingFraction: 0.82), value: library.selection.isEmpty)
            // Its shortcuts must not work behind the open photo.
            .disabled(openPhoto != nil)
            .accessibilityHidden(openPhoto != nil)

            if let photo = openPhoto {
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
        .onChange(of: isConnected, initial: true) { if isConnected { library.connected() } }
    }

    private static let animation = Animation.smooth(duration: 0.28)

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Photos")
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.ink)
                Text(subtitle)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .contentTransition(.opacity)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            RoundButton(symbol: "arrow.clockwise", label: "Refresh", isEnabled: isConnected && library.status != .loading, action: library.reload)
                .keyboardShortcut("r", modifiers: .command)
            DownloadsButton(downloads: downloads, location: location, isOpen: $showsDownloads)
            DownloadLocationMenu(location: location)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background { Button("Select All", action: library.selectAll).keyboardShortcut("a", modifiers: .command).hidden() }
    }

    private var subtitle: String {
        guard library.status == .loaded else { return "On \(device.name)" }
        return "\(library.total.photosText) on \(device.name)" + (isConnected ? "" : ", last known")
    }

    /// Each can be in another folder.
    private func download(_ photos: [Photo]) {
        for photo in photos { downloads.start([photo.file], in: photo.folders, of: device, to: location) }
    }
}
