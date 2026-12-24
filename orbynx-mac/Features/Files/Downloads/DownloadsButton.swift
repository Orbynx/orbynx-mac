import SwiftUI

/// Opens the list of downloads. A ring around it shows how far they are.
struct DownloadsButton: View {
    let downloads: DownloadManager
    let location: DownloadLocation
    @Binding var isOpen: Bool

    @State private var hovering = false

    var body: some View {
        let progress = downloads.progress
        Button { isOpen.toggle() } label: {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 15, weight: .semibold))
                .symbolVariant(progress == nil ? .none : .fill)
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Circle().fill(hovering || isOpen ? Theme.subtleSurface : Theme.surface))
                .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: progress == nil ? 1 : 2.5))
                .overlay {
                    if let progress {
                        Circle().inset(by: 1.25)
                            .trim(from: 0, to: max(0.03, progress))
                            .stroke(Theme.accent, style: .init(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.2), value: progress)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("j", modifiers: [.command, .shift])
        .onHover { hovering = $0 }
        .help("Downloads")
        .accessibilityLabel("Downloads")
        .accessibilityValue(progress.map { "\(Int($0 * 100)) percent" } ?? "")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            DownloadsView(downloads: downloads, location: location)
        }
    }
}
