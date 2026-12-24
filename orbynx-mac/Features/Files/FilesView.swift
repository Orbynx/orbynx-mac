import SwiftUI

/// The Files page of one linked device: browse its folders, select files and
/// download them.
struct FilesView: View {
    let device: LinkedDevice
    let browser: FileBrowser
    let downloads: DownloadManager
    var location = DownloadLocation.shared

    @State private var appeared = false
    @State private var showsDownloads = false

    private var listing: FileBrowser.Listing { browser.listing }
    private var isConnected: Bool { device.status == .connected }
    /// For the breadcrumbs.
    private var stepAnimation: Animation { .smooth(duration: 0.3) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                header
                navigation
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            .padding(.bottom, 12)
            .entrance(appeared, delay: 0)

            let path = listing.path
            PageSlider(id: path, isForward: browser.wentDeeper) {
                FileGrid(
                    listing: listing, selection: browser.selection, isReloading: browser.isReloading, deviceName: device.name,
                    scrollOffset: browser.scrollOffset(of: path),
                    onOpen: { folder in withAnimation(stepAnimation) { browser.open(folder) } },
                    onToggle: browser.toggle, onSelectRange: browser.selectRange,
                    onLoadMore: browser.loadMore, onTryAgain: browser.reload,
                    onScroll: { browser.scrolled(to: $0, in: path) }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .entrance(appeared, delay: 0.08)
        }
        .frame(maxWidth: 1240)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) {
            if !browser.selection.isEmpty {
                SelectionBar(entries: browser.selectedEntries, onDownload: download, onClear: browser.clearSelection)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: browser.selection.isEmpty)
        .onAppear { appeared = true }
        .onChange(of: isConnected, initial: true) { if isConnected { browser.connected() } }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Files")
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.ink)
                Text(subtitle)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .contentTransition(.opacity)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            DownloadsButton(downloads: downloads, location: location, isOpen: $showsDownloads)
            DownloadLocationMenu(location: location)
            Button(browser.isEverythingSelected ? "Deselect All" : "Select All") {
                if browser.isEverythingSelected { browser.clearSelection() } else { browser.selectAll() }
            }
            .buttonStyle(SecondaryButtonStyle())
            .keyboardShortcut("a", modifiers: .command)
            .disabled(listing.entries.isEmpty)
            .opacity(listing.entries.isEmpty ? 0.5 : 1)
            .help(listing.hasMore ? "Only what is loaded so far" : "Everything in this folder")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var subtitle: String {
        guard listing.status == .loaded else { return "On \(device.name)" }
        let count = listing.total == 1 ? "1 item" : "\(listing.total.formatted()) items"
        let loaded = listing.hasMore ? ", \(listing.entries.count.formatted()) loaded" : ""
        return "\(count) on \(device.name)\(loaded)" + (isConnected ? "" : ", last known")
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            RoundButton(symbol: "chevron.left", label: "Back to the folder above", isEnabled: !browser.path.isEmpty) {
                goBack(to: browser.path.count - 1)
            }
            .keyboardShortcut(.upArrow, modifiers: .command)
            BreadcrumbBar(
                steps: ["Internal storage"] + browser.path.map { FileEntry(name: $0, kind: .folder, modified: 0).displayName },
                rootSymbol: device.kind.symbol, onSelect: goBack
            )
            RoundButton(symbol: "arrow.clockwise", label: "Refresh", isEnabled: isConnected && listing.status != .loading, action: browser.reload)
                .keyboardShortcut("r", modifiers: .command)
        }
        .padding(5)
        .background(Capsule().fill(Theme.subtleSurface))
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }

    private func download() {
        downloads.start(browser.selectedEntries, in: listing.path, of: device, to: location)
        browser.clearSelection()
        showsDownloads = true
    }

    private func goBack(to depth: Int) {
        withAnimation(stepAnimation) { browser.goBack(to: depth) }
    }
}

private struct RoundButton: View {
    let symbol: String
    let label: String
    let isEnabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.surface).shadow(color: Theme.shadow(hovering && isEnabled ? 0.14 : 0.06), radius: 4, y: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
