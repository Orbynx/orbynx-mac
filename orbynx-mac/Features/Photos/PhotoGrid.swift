import AppKit
import SwiftUI

/// All photos by month, or why there are none.
struct PhotoGrid: View {
    let library: PhotoLibrary
    let deviceName: String
    let isConnected: Bool
    var onOpen: (Photo) -> Void
    @State private var position: ScrollPosition

    init(library: PhotoLibrary, deviceName: String, isConnected: Bool, onOpen: @escaping (Photo) -> Void) {
        (self.library, self.deviceName, self.isConnected, self.onOpen) = (library, deviceName, isConnected, onOpen)
        _position = State(initialValue: ScrollPosition(y: library.scrollOffset))
    }

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 8)]

    var body: some View {
        ZStack {
            switch library.status {
            case .loading:
                ProgressView().controlSize(.large).transition(.opacity)
            case .loaded where library.photos.isEmpty:
                PageMessage(symbol: "photo", title: "No photos yet", detail: "Photos that you take or save on \(deviceName) appear here.")
                    .transition(.opacity)
            case .loaded:
                photos.transition(.opacity)
            case .waiting, .failed(.offline):
                PageMessage(
                    symbol: "wifi.slash", title: "\(deviceName) isn't connected",
                    detail: "The photos appear once the phone connects. This Mac doesn't save them unless you download them."
                )
                .transition(.opacity)
            case .failed(let error):
                PageMessage(
                    symbol: error == .noAccess ? "lock" : "exclamationmark.triangle", title: title(of: error), detail: detail(of: error),
                    onTryAgain: library.reload
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: library.status)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private func title(of error: FileListError) -> String {
        switch error {
        case .noAccess: "\(deviceName) doesn't share its photos yet"
        case .notFound, .unreadable: "The phone can't read its photos"
        case .offline, .disconnected: "The connection was lost"
        case .timedOut: "No answer from \(deviceName)"
        }
    }

    private func detail(of error: FileListError) -> String {
        switch error {
        case .notFound, .unreadable: "Its list of photos may be busy after a restart. Try again in a moment."
        default: error.localizedDescription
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

    @State private var image: CGImage?
    /// The phone has no thumbnail for it.
    @State private var isMissing = false
    @State private var hovering = false

    private struct Load: Hashable {
        let photo: Photo
        let isConnected: Bool
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: click) {
            Rectangle()
                .fill(Theme.subtleSurface)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image = image ?? library.thumbnail(of: photo) {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(hovering ? 1.04 : 1)
                            .transition(.opacity)
                    } else if isMissing {
                        Image(systemName: "photo")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(Theme.tertiaryInk)
                    }
                }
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
        // It is cancelled when the user scrolls on, so the phone only makes what is visible.
        .task(id: Load(photo: photo, isConnected: isConnected)) {
            let loaded = await library.loadThumbnail(of: photo)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { (image, isMissing) = (loaded, loaded == nil && isConnected) }
        }
    }

    private func click() {
        if isSelecting || !NSEvent.modifierFlags.isDisjoint(with: [.command, .shift]) { toggle() } else { onOpen() }
    }

    private func toggle() {
        if NSEvent.modifierFlags.contains(.shift) { library.selectRange(to: photo) } else { library.toggle(photo) }
    }
}
