import SwiftUI

/// One row of a conversation. The text comes from other people, so it is shown
/// as it is, without links or styles.
struct ThreadRowView: View {
    let row: ThreadRow
    let isPointedOut: Bool
    let canSendAgain: Bool
    var onSendAgain: () -> Void
    var onDiscard: () -> Void

    var body: some View {
        switch row.content {
        case .day(let date):
            Text(verbatim: MessageText.day(date))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.secondaryInk)
                .padding(.horizontal, 12)
                .frame(height: 24)
                .background(Capsule().fill(Theme.subtleSurface).strokeBorder(Theme.hairline))
                .padding(.top, 18)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
        case .bubble(let bubble):
            BubbleView(bubble: bubble, isPointedOut: isPointedOut, canSendAgain: canSendAgain, onSendAgain: onSendAgain, onDiscard: onDiscard)
        }
    }
}

private struct BubbleView: View {
    let bubble: ThreadRow.Bubble
    let isPointedOut: Bool
    let canSendAgain: Bool
    var onSendAgain: () -> Void
    var onDiscard: () -> Void

    private var side: HorizontalAlignment { bubble.mine ? .trailing : .leading }

    /// Those in a row look like one: their corners get smaller where they meet.
    private var shape: UnevenRoundedRectangle {
        let (large, small): (CGFloat, CGFloat) = (18, 6)
        return bubble.mine
            ? UnevenRoundedRectangle(topLeadingRadius: large, bottomLeadingRadius: large, bottomTrailingRadius: small, topTrailingRadius: bubble.isFirst ? large : small, style: .continuous)
            : UnevenRoundedRectangle(topLeadingRadius: bubble.isFirst ? large : small, bottomLeadingRadius: small, bottomTrailingRadius: large, topTrailingRadius: large, style: .continuous)
    }

    var body: some View {
        VStack(alignment: side, spacing: 4) {
            Text(verbatim: bubble.text.isEmpty ? "Empty message" : bubble.text)
                .font(.system(size: 13.5))
                .lineSpacing(2)
                .foregroundStyle(bubble.mine ? Theme.onAccent : Theme.ink)
                .textSelection(.enabled)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background {
                    if bubble.mine {
                        shape.fill(Theme.accent).shadow(color: Theme.primary.opacity(0.18), radius: 5, y: 2)
                    } else {
                        shape.fill(Theme.raised).strokeBorder(Theme.edge)
                    }
                }
                .overlay { if isPointedOut { shape.stroke(Theme.highlight, lineWidth: 2.5).padding(-3) } }
                .scaleEffect(isPointedOut ? 1.02 : 1)
                .opacity(bubble.state == .sending ? 0.7 : 1)
                .animation(.easeOut(duration: 0.2), value: bubble.state)
                .contextMenu {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(bubble.text, forType: .string)
                    }
                }
            footer
        }
        .frame(maxWidth: 440, alignment: bubble.mine ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: bubble.mine ? .trailing : .leading)
        .padding(bubble.mine ? .leading : .trailing, 48)
        .padding(.top, bubble.isFirst ? 10 : 3)
    }

    @ViewBuilder private var footer: some View {
        switch bubble.state {
        case .sending:
            caption("Sending…")
        case .failed(let reason):
            VStack(alignment: side, spacing: 5) {
                Label(reason == .unconfirmed ? "Not confirmed" : "Not sent", systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                if let reason {
                    Text(reason.localizedDescription)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondaryInk)
                        .multilineTextAlignment(bubble.mine ? .trailing : .leading)
                }
                HStack(spacing: 7) {
                    // A text that the phone has can only be deleted there.
                    if reason != nil { Button("Dismiss", action: onDiscard).buttonStyle(SecondaryButtonStyle(height: 24)) }
                    Button("Send Again", action: onSendAgain)
                        .buttonStyle(SecondaryButtonStyle(height: 24))
                        .disabled(!canSendAgain)
                        .opacity(canSendAgain ? 1 : 0.5)
                }
            }
            .padding(.bottom, 4)
        case .done:
            if bubble.isLast { caption(bubble.date.formatted(date: .omitted, time: .shortened)) }
        }
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Theme.tertiaryInk)
            .padding(.horizontal, 5)
    }
}
