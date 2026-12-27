import SwiftUI

/// The newest text of a phone, and whether this Mac's clipboard got it.
struct NewestTextCard: View {
    let item: ClipboardSync.Item
    let onCopy: () -> Void
    let onRemove: () -> Void

    /// Enough to recognize it. Laying out all of it would be slow.
    private static let previewLength = 1_200

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Last copied on the phone")
                        .font(Theme.title)
                        .foregroundStyle(Theme.ink)
                    HStack(spacing: 5) {
                        CopyTime(item: item)
                        if let note { Text(verbatim: "· \(note)") }
                    }
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryInk)
                }
                Spacer(minLength: 0)
                if !item.isTooLong { CopyButton(action: onCopy).id(item.id) }
                RoundButton(symbol: "xmark", label: "Remove from history", isEnabled: true, action: onRemove)
            }
            if !item.isTooLong {
                // From the phone: no Markdown, no links.
                Text(verbatim: String(item.text.prefix(Self.previewLength)))
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(3)
                    .lineLimit(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.subtleSurface))
            }
        }
        .padding(20)
        .cardStyle()
    }

    private var note: String? {
        if item.isTooLong { return "Too long to send" }
        return item.isPlaced ? "Put on this Mac's clipboard" : "Not on this Mac's clipboard yet"
    }
}

/// The texts before the newest one. A click puts one on this Mac's clipboard again.
struct EarlierTextsCard: View {
    let items: [ClipboardSync.Item]
    let onCopy: (ClipboardSync.Item.ID) -> Void
    let onRemove: (ClipboardSync.Item.ID) -> Void
    /// Takes away the newest one too.
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Earlier")
                        .font(Theme.title)
                        .foregroundStyle(Theme.ink)
                    Text("Click a text to copy it again.")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondaryInk)
                }
                Spacer(minLength: 0)
                Button("Clear All", action: onClear)
                    .buttonStyle(SecondaryButtonStyle())
                    .help("Forget all texts of this phone")
            }
            .padding(.horizontal, 10)
            VStack(spacing: 2) {
                ForEach(items) { item in
                    EarlierTextRow(item: item) { onCopy(item.id) } onRemove: { onRemove(item.id) }
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 20)
        .padding(.bottom, 10)
        .cardStyle()
    }
}

private struct EarlierTextRow: View {
    let item: ClipboardSync.Item
    let onCopy: () -> Void
    let onRemove: () -> Void
    @State private var hovering = false
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                onCopy()
                copies += 1
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        // From the phone: no Markdown, no links.
                        Text(verbatim: item.summary)
                            .font(Theme.body)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        CopyTime(item: item)
                            .font(Theme.caption)
                            .foregroundStyle(Theme.tertiaryInk)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isCopied ? Theme.success : hovering ? Theme.ink : Theme.tertiaryInk)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Copy")
            .accessibilityHint("Copies it on this Mac")
            RoundButton(symbol: "xmark", label: "Remove from history", isEnabled: true, action: onRemove)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.primary.opacity(hovering ? (Theme.isDark ? 0.09 : 0.05) : 0))
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .modifier(CopiedMark(copies: copies, isCopied: $isCopied))
    }
}

private struct CopyButton: View {
    let action: () -> Void
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        Button(isCopied ? "Copied" : "Copy") {
            action()
            copies += 1
        }
        .buttonStyle(SecondaryButtonStyle())
        .modifier(CopiedMark(copies: copies, isCopied: $isCopied))
    }
}

/// Says for a moment that something was copied, again after each click.
private struct CopiedMark: ViewModifier {
    let copies: Int
    @Binding var isCopied: Bool

    func body(content: Content) -> some View {
        content
            .animation(.smooth(duration: 0.2), value: isCopied)
            .task(id: copies) {
                guard copies > 0 else { return }
                isCopied = true
                try? await Task.sleep(for: .seconds(1.5))
                if !Task.isCancelled { isCopied = false }
            }
    }
}

private struct CopyTime: View {
    let item: ClipboardSync.Item

    var body: some View { Text(item.copiedAt, format: .dateTime.day().month().hour().minute()) }
}
