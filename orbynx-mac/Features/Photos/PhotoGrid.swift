import AppKit
import OrbynxProtocol
import SwiftUI

/// The photos of one album by month, or why there are none.
struct PhotoGrid: View {
    let album: PhotoAlbum
    let library: PhotoLibrary
    let deviceName: String
    let isConnected: Bool
    var onOpen: (Photo) -> Void
    @State private var position: ScrollPosition

    init(album: PhotoAlbum, library: PhotoLibrary, deviceName: String, isConnected: Bool, onOpen: @escaping (Photo) -> Void) {
        (self.album, self.library, self.deviceName, self.isConnected, self.onOpen) = (album, library, deviceName, isConnected, onOpen)
        _position = State(initialValue: ScrollPosition(y: library.scrollOffset))
    }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 8)]

    var body: some View {
        PhotoStatusView(status: library.status, deviceName: deviceName, onTryAgain: library.reload) {
            if library.photos.isEmpty { empty } else { photos }
        }
    }

    private var empty: some View {
        album.kind == .favorites
            ? PageMessage(
                symbol: "heart", title: "No favorites yet",
                detail: "Photos that you mark as favorites on \(deviceName) appear here, if its gallery app shares them with Android."
            )
            : PageMessage(symbol: "photo", title: "No photos here", detail: "Photos in the album \(album.displayName) on \(deviceName) appear here.")
    }

    private var photos: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(library.months) { month in
                    Section {
                        ForEach(month.photos) { photo in
                            PhotoTile(
                                photo: photo, library: library, isConnected: isConnected,
                                isSelected: library.selection.contains(photo.id), isSelecting: !library.selection.isEmpty,
                                onOpen: { onOpen(photo) }
                            )
                        }
                    } header: {
                        Text(month.title)
                            .font(Theme.title)
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 14)
                            .padding(.bottom, 2)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .padding(.horizontal, 24)
            if library.hasMore { more }
            Color.clear.frame(height: 96) // Room for the selection bar.
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: Double.self) { geometry in
            (geometry.contentOffset.y + geometry.contentInsets.top).rounded()
        } action: { _, offset in
            library.scrollOffset = offset
        }
    }

    /// Loads the next page when the user gets here.
    private var more: some View {
        LazyVStack {
            Group {
                if library.couldNotLoadMore {
                    Button("Load More", action: library.loadMore).buttonStyle(SecondaryButtonStyle(height: 30))
                } else {
                    // Again after each page: this can still be visible then.
                    ProgressView().controlSize(.small).task(id: library.next) { library.loadMore() }
                }
            }
            .frame(height: 56)
        }
    }
}

/// One photo, cut to a square. Clicking opens it. The mark in the corner
/// selects it, and so does a click with ⌘ or while others are selected.
private struct PhotoTile: View {
    let photo: Photo
    let library: PhotoLibrary
    let isConnected: Bool
    let isSelected: Bool
    let isSelecting: Bool
    var onOpen: () -> Void

    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: click) {
            PhotoThumbnail(photo: photo, pictures: library.pictures, isConnected: isConnected, isZoomed: hovering)
                .clipShape(shape)
                .overlay(shape.strokeBorder(isSelected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.hairline), lineWidth: isSelected ? 3 : 1))
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo, \(photo.dateText)")
        .accessibilityHint(isSelecting ? "Selects the photo" : "Opens the photo")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .overlay(alignment: .topLeading) {
            if hovering || isSelecting {
                SelectionMark(isSelected: isSelected, isProminent: true, action: toggle)
                    .accessibilityLabel(isSelected ? "Deselect" : "Select")
                    .padding(4)
            }
        }
        .animation(.easeOut(duration: 0.18), value: hovering)
        .animation(.easeOut(duration: 0.16), value: isSelected)
        .onHover { hovering = $0 }
    }

    private func click() {
        if isSelecting || !NSEvent.modifierFlags.isDisjoint(with: [.command, .shift]) { toggle() } else { onOpen() }
    }

    private func toggle() {
        if NSEvent.modifierFlags.contains(.shift) { library.selectRange(to: photo) } else { library.toggle(photo) }
    }
}
