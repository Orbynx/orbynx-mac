import SwiftUI

/// What phones send to this Mac, and what became of it. The newest is on top.
struct IncomingList: View {
    let received: ReceivedFiles

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(received.groups.reversed()) { group in
                    IncomingRow(group: group, onReveal: { received.reveal(group) }, onRemove: { received.remove(group) })
                        .transition(.opacity.combined(with: .offset(y: -8)))
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: CGFloat(min(received.groups.count, 2)) * 58 - 6)
    }
}

private struct IncomingRow: View {
    let group: IncomingFiles
    let onReveal: () -> Void
    let onRemove: () -> Void

    private var isFinished: Bool { if case .finished = group.state { true } else { false } }
    private var isFailed: Bool { if case .failed = group.state { true } else { false } }

    var body: some View {
        HStack(spacing: 11) {
            ring
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: group.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if group.state == .loading {
                    Text(verbatim: "From \(group.deviceName)").lineLimit(1).foregroundStyle(Theme.secondaryInk)
                }
                Text(verbatim: group.statusText)
                    .lineLimit(1)
                    .monospacedDigit()
                    .foregroundStyle(isFailed ? Theme.danger : isFinished ? Theme.success : Theme.secondaryInk)
                    .help(Text(verbatim: group.statusText))
            }
            .font(.system(size: 11))
            Spacer(minLength: 0)
            if !group.saved.isEmpty, group.state.isOver { button("folder", "Show in Finder", onReveal) }
            button("xmark", group.state.isOver ? "Remove from the list" : "Stop receiving", onRemove)
        }
        .padding(.horizontal, 5)
        .frame(height: 52)
        .animation(.smooth(duration: 0.25), value: group.state)
        .accessibilityElement(children: .contain)
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Theme.primary.opacity(0.14), lineWidth: 3.5)
            if isFinished {
                Circle().fill(Theme.success)
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.surface)
            } else if isFailed {
                Image(systemName: "exclamationmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.danger)
            } else {
                Circle()
                    .trim(from: 0, to: group.progress ?? 0)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.2), value: group.progress)
                Image(systemName: "arrow.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.primary)
            }
        }
        .frame(width: 38, height: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(Text(group.progress ?? 0, format: .percent.precision(.fractionLength(0))))
    }

    private func button(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Theme.secondaryInk)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
