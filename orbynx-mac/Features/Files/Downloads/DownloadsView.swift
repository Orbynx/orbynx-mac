import AppKit
import SwiftUI

/// The download manager: every download since the app was opened, and what can
/// be done with each. Shown in a popover, as in a browser.
struct DownloadsView: View {
    let downloads: DownloadManager
    let location: DownloadLocation

    static let width: CGFloat = 400
    private static let maxListHeight: CGFloat = 420
    private static let spacing: CGFloat = 2
    private static let margin: CGFloat = 8

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Downloads")
                    .font(Theme.title)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button("Clear") { withAnimation(.smooth(duration: 0.25)) { downloads.clear() } }
                    .buttonStyle(SecondaryButtonStyle(height: 26))
                    .disabled(!downloads.canClear)
                    .opacity(downloads.canClear ? 1 : 0.45)
                    .help("Take finished downloads off the list. The files stay.")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            line
            if downloads.downloads.isEmpty {
                empty
            } else {
                // Calculated: rows are made only when they are visible, so
                // the list can't tell its own height.
                let count = CGFloat(downloads.downloads.count)
                ScrollView { list }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(Self.maxListHeight, count * (DownloadRow.height + Self.spacing) - Self.spacing + 2 * Self.margin))
            }
        }
        .frame(width: Self.width)
        .background(Theme.surface)
    }

    private var line: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }

    private var list: some View {
        LazyVStack(spacing: Self.spacing) {
            ForEach(downloads.downloads) { DownloadRow(download: $0, downloads: downloads) }
        }
        .padding(Self.margin)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.tertiaryInk)
                .padding(.bottom, 4)
            Text("No downloads yet")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.ink)
            Text("Select files and choose Download. They are saved in \(location.displayPath).")
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
        // Fixed: with text that wraps, a window that fits its content can try sizes forever, and crash.
        .frame(width: Self.width, height: 180)
    }
}

/// One download. When it is finished, a click opens it, and a click on its
/// icon shows it in Finder.
private struct DownloadRow: View {
    let download: Download
    let downloads: DownloadManager

    /// Room for the name and two lines of an error.
    static let height: CGFloat = 60

    @State private var hovering = false
    /// It was moved or deleted since.
    @State private var isMissing = false

    private var isFinished: Bool { download.state == .finished }
    private var isFailed: Bool { if case .failed = download.state { true } else { false } }

    var body: some View {
        HStack(spacing: 11) {
            Button { isMissing = !downloads.reveal(download) } label: {
                FileIcon(entry: download.entry, size: 38)
                    .opacity(isMissing || download.state == .cancelled ? 0.4 : 1)
                    .contentShape(Rectangle())
            }
            .buttonStyle(QuietStyle())
            .disabled(!isFinished)
            .help(isFinished ? "Show in Finder" : "")
            .accessibilityLabel("Show \(download.entry.displayName) in Finder")

            Button { isMissing = !downloads.open(download) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isMissing || download.state == .cancelled ? Theme.secondaryInk : Theme.ink)
                        .strikethrough(isMissing || download.state == .cancelled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if download.state.isRunning || download.state == .paused { ProgressLine(value: download.progress, isPaused: download.state == .paused) }
                    Text(isMissing ? "Moved or deleted" : download.statusText)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(isFailed ? Theme.danger : Theme.secondaryInk)
                        .lineLimit(isFailed ? 2 : 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(QuietStyle())
            .disabled(!isFinished)
            .help(isFinished ? "Open" : download.entry.displayName)

            actions
        }
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Theme.subtleSurface : .clear))
        .onHover {
            hovering = $0
            if $0, isFinished { isMissing = download.saved?.exists != true }
        }
        .contextMenu {
            if isFinished {
                Button("Open") { isMissing = !downloads.open(download) }
                Button("Show in Finder") { isMissing = !downloads.reveal(download) }
                Divider()
            }
            if !download.state.isOpen { Button("Remove from List") { downloads.remove(download) } }
        }
    }

    /// The name on this Mac, which can have a number.
    private var name: String { download.saved?.url.lastPathComponent ?? download.entry.displayName }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 2) {
            switch download.state {
            case .waiting, .preparing, .loading:
                RowButton(symbol: "pause.fill", label: "Pause") { downloads.pause(download) }
                RowButton(symbol: "xmark", label: "Cancel") { downloads.cancel(download) }
            case .paused:
                RowButton(symbol: "play.fill", label: "Resume") { downloads.resume(download) }
                RowButton(symbol: "xmark", label: "Cancel") { downloads.cancel(download) }
            case .failed, .cancelled:
                RowButton(symbol: "arrow.clockwise", label: "Try Again") { downloads.resume(download) }
                RowButton(symbol: "xmark", label: "Remove from List") { downloads.remove(download) }
            case .finished:
                RowButton(symbol: "folder", label: "Show in Finder") { isMissing = !downloads.reveal(download) }
                RowButton(symbol: "xmark", label: "Remove from List") { downloads.remove(download) }
            }
        }
    }
}

/// Only the label. `.plain` would dim every download that isn't finished.
private struct QuietStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct RowButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(hovering ? Theme.ink : Theme.secondaryInk)
                .frame(width: 28, height: 28)
                .background(Circle().fill(hovering ? AnyShapeStyle(Theme.accentWash) : AnyShapeStyle(.clear)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct ProgressLine: View {
    /// `nil` if it can't be told: the line stays empty.
    let value: Double?
    let isPaused: Bool

    var body: some View {
        Capsule().fill(Theme.hairline)
            .frame(height: 4)
            .overlay {
                GeometryReader { line in
                    Capsule()
                        .fill(isPaused ? AnyShapeStyle(Theme.tertiaryInk) : AnyShapeStyle(Theme.accent))
                        .frame(width: line.size.width * (value ?? 0))
                        .animation(.linear(duration: 0.2), value: value)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Progress")
            .accessibilityValue(value.map { "\(Int($0 * 100)) percent" } ?? "Unknown")
    }
}
