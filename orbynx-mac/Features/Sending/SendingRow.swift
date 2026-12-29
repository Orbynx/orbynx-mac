import SwiftUI

/// What is on its way, and what became of it. The newest is on top.
struct SendingList: View {
    let box: SendBox

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(box.sendings.reversed()) { sending in
                    SendingRow(sending: sending, onRetry: { box.retry(sending.id) }, onRemove: { box.dismiss(sending.id) })
                        .transition(.opacity.combined(with: .offset(y: -8)))
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: CGFloat(min(box.sendings.count, 3)) * 58 - 6)
    }
}

/// One sending: a ring with its progress, its files and its phone.
struct SendingRow: View {
    let sending: Sending
    let onRetry: () -> Void
    let onRemove: () -> Void

    private var isProblem: Bool {
        switch sending.state {
        case .declined, .stopped, .failed: true
        default: false
        }
    }

    private var isFinished: Bool { if case .finished = sending.state { true } else { false } }

    var body: some View {
        HStack(spacing: 11) {
            ring
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: sending.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: sending.state == .sending ? "To \(sending.deviceName)" : sending.statusText)
                    .lineLimit(1)
                    .foregroundStyle(isProblem ? Theme.danger : isFinished ? Theme.success : Theme.secondaryInk)
                if sending.state == .sending {
                    Text(verbatim: sending.statusText).lineLimit(1).monospacedDigit().foregroundStyle(Theme.secondaryInk)
                }
            }
            .font(.system(size: 11))
            Spacer(minLength: 0)
            if isProblem { button("arrow.clockwise", "Try again", onRetry) }
            button("xmark", sending.state.isOver ? "Remove" : "Stop sending", onRemove)
        }
        .padding(.horizontal, 5)
        .frame(height: 52)
        .animation(.smooth(duration: 0.25), value: sending.state)
        .accessibilityElement(children: .contain)
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(Theme.primary.opacity(0.14), lineWidth: 3.5)
            if isFinished {
                Circle().fill(Theme.success)
                Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.surface)
            } else if isProblem {
                Image(systemName: "exclamationmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.danger)
            } else if sending.state == .sending || sending.sent > 0 {
                Circle()
                    .trim(from: 0, to: sending.progress ?? 0)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.2), value: sending.progress)
                Text(verbatim: "\(Int((sending.progress ?? 0) * 100))%")
                    .font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(Theme.ink)
            } else {
                Image(systemName: sending.deviceKind.symbol)
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.primary).symbolEffect(.pulse)
            }
        }
        .frame(width: 38, height: 38)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue(Text(sending.progress ?? 0, format: .percent.precision(.fractionLength(0))))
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
