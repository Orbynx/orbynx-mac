import AppKit
import OrbynxProtocol
import SwiftUI

/// One file or folder. Clicking opens a folder and selects a file. The mark in
/// the corner selects both, and so does a click with ⌘.
struct FileCard: View {
    let entry: FileEntry
    /// The names of the folders it is in.
    let path: [String]
    let isSelected: Bool
    /// Something is selected, so every mark stands out.
    let isSelecting: Bool
    var onOpen: () -> Void
    var onToggle: () -> Void
    /// ⇧ was held: everything from the last one to this one.
    var onSelectRange: () -> Void

    @State private var hovering = false
    @State private var showsInfo = false

    static let height: CGFloat = 168

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        Button(action: click) {
            VStack(spacing: 10) {
                FileIcon(entry: entry, isAtTop: path.isEmpty, size: 72)
                    .scaleEffect(hovering ? 1.05 : 1)
                    .padding(.top, 8)
                Spacer(minLength: 0)
                VStack(spacing: 3) {
                    Text(entry.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(entry.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(1)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .background {
                shape.fill(Theme.raised)
                    .shadow(color: Theme.isDark && hovering ? Theme.primary.opacity(0.2) : Theme.shadow(hovering ? 0.10 : 0.035), radius: hovering ? 18 : 8, y: hovering ? 9 : 3)
                if isSelected { shape.fill(Theme.accentWash) }
            }
            .overlay(shape.strokeBorder(isSelected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.edge), lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(CardPressStyle())
        .accessibilityLabel("\(entry.displayName), \(entry.kindTitle), \(entry.summary)")
        .accessibilityHint(entry.isFolder ? "Opens the folder" : "Selects the file")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .overlay(alignment: .topLeading) {
            SelectionMark(isSelected: isSelected, isProminent: hovering || isSelecting, action: toggle)
                .accessibilityLabel(isSelected ? "Deselect \(entry.displayName)" : "Select \(entry.displayName)")
                .padding(7)
        }
        .overlay(alignment: .topTrailing) {
            InfoButton(isProminent: hovering || showsInfo) { showsInfo.toggle() }
                .accessibilityLabel("Information about \(entry.displayName)")
                .popover(isPresented: $showsInfo, arrowEdge: .bottom) { FileInfoView(entry: entry, path: path) }
                .padding(7)
        }
        .offset(y: hovering ? -2 : 0)
        .animation(.spring(response: 0.32, dampingFraction: 0.75), value: hovering)
        .animation(.easeOut(duration: 0.16), value: isSelected)
        .animation(.easeOut(duration: 0.16), value: isSelecting)
        .onHover { hovering = $0 }
        .help(entry.displayName)
    }

    private func click() {
        if entry.isFolder, NSEvent.modifierFlags.isDisjoint(with: [.command, .shift]) { onOpen() } else { toggle() }
    }

    private func toggle() {
        if NSEvent.modifierFlags.contains(.shift) { onSelectRange() } else { onToggle() }
    }
}

private struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private struct InfoButton: View {
    let isProminent: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "info.circle")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(hovering ? Theme.ink : isProminent ? Theme.secondaryInk : Theme.tertiaryInk)
                .frame(width: 30, height: 30)
                .background(Circle().fill(hovering ? AnyShapeStyle(Theme.accentWash) : AnyShapeStyle(.clear)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Information")
    }
}

/// The place of a card while its folder loads.
struct FileCardPlaceholder: View {
    @State private var isDim = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        VStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.hairline).frame(width: 60, height: 60)
            Spacer(minLength: 0)
            Capsule().fill(Theme.hairline).frame(width: 96, height: 9)
            Capsule().fill(Theme.hairline.opacity(0.7)).frame(width: 64, height: 7)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .frame(height: FileCard.height)
        .opacity(isDim ? 0.45 : 1)
        .background(shape.fill(Theme.surface))
        .overlay(shape.strokeBorder(Theme.hairline))
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.85).repeatForever()) { isDim = true }
        }
        .accessibilityHidden(true)
    }
}
