import SwiftUI

/// The content of one folder: its cards, or why there are none.
struct FileGrid: View {
    let listing: FileBrowser.Listing
    let selection: Set<FileEntry.ID>
    let isReloading: Bool
    let deviceName: String
    var onOpen: (FileEntry) -> Void
    var onToggle: (FileEntry) -> Void
    var onSelectRange: (FileEntry) -> Void
    var onLoadMore: () -> Void
    var onTryAgain: () -> Void
    var onScroll: (Double) -> Void
    @State private var position: ScrollPosition

    init(
        listing: FileBrowser.Listing, selection: Set<FileEntry.ID>, isReloading: Bool, deviceName: String, scrollOffset: Double,
        onOpen: @escaping (FileEntry) -> Void, onToggle: @escaping (FileEntry) -> Void, onSelectRange: @escaping (FileEntry) -> Void,
        onLoadMore: @escaping () -> Void, onTryAgain: @escaping () -> Void, onScroll: @escaping (Double) -> Void
    ) {
        self.listing = listing
        self.selection = selection
        self.isReloading = isReloading
        self.deviceName = deviceName
        self.onOpen = onOpen
        self.onToggle = onToggle
        self.onSelectRange = onSelectRange
        self.onLoadMore = onLoadMore
        self.onTryAgain = onTryAgain
        self.onScroll = onScroll
        _position = State(initialValue: ScrollPosition(y: scrollOffset))
    }

    private let columns = [GridItem(.adaptive(minimum: 158, maximum: 240), spacing: 14)]

    var body: some View {
        ZStack {
            switch listing.status {
            case .loading:
                Placeholders(columns: columns).transition(.opacity)
            case .loaded where listing.entries.isEmpty:
                FilesMessage(symbol: "folder", title: "This folder is empty", detail: "Hidden files are left out.")
                    .transition(.opacity)
            case .loaded:
                cards.transition(.opacity)
            case .waiting, .failed(.offline):
                FilesMessage(symbol: "wifi.slash", title: "\(deviceName) isn't connected", detail: FileListError.offline.localizedDescription)
                    .transition(.opacity)
            case .failed(let error):
                FilesMessage(
                    symbol: error == .noAccess || error == .unreadable ? "lock" : "exclamationmark.triangle",
                    title: title(of: error), detail: error.localizedDescription, onTryAgain: onTryAgain
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: listing.status)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cards: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(listing.entries) { entry in
                    FileCard(
                        entry: entry, path: listing.path, isSelected: selection.contains(entry.id), isSelecting: !selection.isEmpty,
                        onOpen: { onOpen(entry) }, onToggle: { onToggle(entry) }, onSelectRange: { onSelectRange(entry) }
                    )
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            if listing.hasMore { more }
            Color.clear.frame(height: 96) // Room for the selection bar.
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: Double.self) { geometry in
            (geometry.contentOffset.y + geometry.contentInsets.top).rounded()
        } action: { _, offset in
            onScroll(offset)
        }
        .opacity(isReloading ? 0.55 : 1)
        .allowsHitTesting(!isReloading) // Clicks on a mark would reach the card: see `SelectionMark`.
        .animation(.easeOut(duration: 0.2), value: isReloading)
    }

    /// Loads the next page when the user gets here.
    private var more: some View {
        LazyVStack {
            Group {
                if listing.couldNotLoadMore {
                    Button("Load More", action: onLoadMore).buttonStyle(SecondaryButtonStyle(height: 30))
                } else {
                    ProgressView().controlSize(.small)
                        // Again after each page: this can still be visible then.
                        .task(id: "\(listing.next ?? "") \(isReloading)") { onLoadMore() }
                }
            }
            .frame(height: 56)
        }
    }

    private func title(of error: FileListError) -> String {
        switch error {
        case .noAccess: "\(deviceName) doesn't share its files yet"
        case .notFound: "This folder isn't there any more"
        case .unreadable: "The phone can't open this folder"
        case .offline, .disconnected: "The connection was lost"
        case .timedOut: "No answer from \(deviceName)"
        }
    }
}

/// Fades in late, so that a quick answer never shows it.
private struct Placeholders: View {
    let columns: [GridItem]
    @State private var isVisible = false

    var body: some View {
        // An overlay, because the cards are higher than the page and must not
        // push the header out of it.
        Color.clear.overlay(alignment: .top) {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(0..<18, id: \.self) { _ in FileCardPlaceholder() }
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
        }
        .clipped()
        .opacity(isVisible ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.25).delay(0.18)) { isVisible = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

private struct FilesMessage: View {
    let symbol: String
    let title: String
    let detail: String
    var onTryAgain: (() -> Void)?

    var body: some View {
        VStack(spacing: 18) {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 80, height: 80)
                .background(shape.fill(Theme.accentWash))
                .overlay(shape.strokeBorder(Theme.primary.opacity(0.10)))
                .accessibilityHidden(true)
            VStack(spacing: 7) {
                Text(title)
                    .font(Theme.display(20))
                    .foregroundStyle(Theme.ink)
                Text(detail)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(3)
                    .frame(maxWidth: 380)
            }
            .multilineTextAlignment(.center)
            if let onTryAgain { Button("Try Again", action: onTryAgain).buttonStyle(PrimaryButtonStyle()) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
