import SwiftUI
import UniformTypeIdentifiers

/// What is selected, and what can be done with it. Floats over the files.
struct SelectionBar: View {
    let entries: [FileEntry]
    let location: DownloadLocation
    var onClear: () -> Void

    @State private var showsNotice = false

    var body: some View {
        let text = entries.selectionText
        HStack(spacing: 14) {
            Button(action: onClear) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(0.14)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help("Clear the selection")
            .accessibilityLabel("Clear the selection")

            VStack(alignment: .leading, spacing: 1) {
                Text(text.count)
                    .font(.system(size: 13, weight: .semibold))
                if let size = text.size {
                    Text(size)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .monospacedDigit()
            .contentTransition(.numericText())
            .fixedSize()
            .padding(.trailing, 22)

            // Downloading isn't built yet: the button only says so.
            Button { showsNotice = true } label: {
                Label("Download", systemImage: "arrow.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.inkOnWhite)
                    .padding(.horizontal, 17)
                    .frame(height: 34)
                    .background(Capsule().fill(.white))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showsNotice, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Not available yet")
                        .font(Theme.title)
                        .foregroundStyle(Theme.ink)
                    Text("Orbynx can't download files yet. Later, it will save them in \(location.displayPath).")
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(width: 280, alignment: .leading)
            }
        }
        .foregroundStyle(.white)
        .padding(.leading, 10)
        .padding(.trailing, 9)
        .frame(height: 54)
        .background(Capsule().fill(Theme.hero).shadow(color: Theme.primary.opacity(0.32), radius: 22, y: 10))
        .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: entries.count)
    }
}

/// Shows where files will be saved, and lets the user change it.
struct DownloadLocationMenu: View {
    let location: DownloadLocation

    @State private var isChoosing = false
    @State private var error: String?
    @State private var hovering = false

    var body: some View {
        Menu {
            Section("Save downloads in") {
                Button("Choose Another Folder…", systemImage: "folder.badge.plus") { isChoosing = true }
                Button("Use the Default Folder", systemImage: "arrow.uturn.backward") { location.reset() }
                    .disabled(location.isDefault)
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(location.displayPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 210)
                    .fixedSize()
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.tertiaryInk)
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 13)
            .frame(height: 34)
            .background(Capsule().fill(hovering ? Theme.subtleSurface : Theme.surface))
            .overlay(Capsule().strokeBorder(Theme.hairline))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .help("Where downloads will be saved: \(location.displayPath)")
        .accessibilityLabel("Download folder: \(location.displayPath)")
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { result in
            do { try location.choose(result.get()) } catch { self.error = error.localizedDescription }
        }
        .fileDialogDefaultDirectory(location.folder)
        .fileDialogConfirmationLabel("Save Here")
        .alert("The folder couldn't be used", isPresented: .constant(error != nil)) {
            Button("OK") { error = nil }
        } message: {
            Text(error ?? "")
        }
    }
}
