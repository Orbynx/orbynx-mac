import SwiftUI

/// Where a reply is written: the answers that the app suggests, the text, and
/// the button that shows how far it is.
struct ReplyField: View {
    enum Phase { case writing, sending, sent }

    let title: String
    let choices: [String]
    @Binding var text: String
    let phase: Phase
    let isEnabled: Bool
    let shape: Namespace.ID
    var onSend: (String) -> Void
    var onCancel: () -> Void

    @FocusState private var isFocused: Bool

    private var canSend: Bool { isEnabled && phase == .writing && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if !choices.isEmpty {
                HStack(spacing: 7) {
                    ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                        Button { onSend(choice) } label: { Text(verbatim: choice).lineLimit(1) }
                            .buttonStyle(SecondaryButtonStyle(height: 28))
                    }
                }
                .disabled(!isEnabled || phase != .writing)
                .opacity(isEnabled ? 1 : 0.5)
                .transition(.opacity)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(text: $text, axis: .vertical) { Text(verbatim: "Reply to \(title)…") }
                    .textFieldStyle(.plain)
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1...5)
                    .focused($isFocused)
                    .onSubmit { if canSend { onSend(text) } }
                    .onKeyPress(.escape) {
                        onCancel()
                        return .handled
                    }
                    .disabled(phase != .writing)
                    .padding(.vertical, 9)
                Button { onSend(text) } label: { sendIcon }
                    .buttonStyle(UndimmedButtonStyle())
                    .disabled(!canSend)
                    .padding(.bottom, 4)
                    .help("Send")
                    .accessibilityLabel(phase == .sending ? "Sending" : phase == .sent ? "Sent" : "Send")
            }
            .padding(.leading, 15)
            .padding(.trailing, 5)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.subtleSurface)
                    .strokeBorder(isFocused ? AnyShapeStyle(Theme.primary.opacity(0.55)) : AnyShapeStyle(Theme.hairline))
                    .matchedGeometryEffect(id: "reply", in: shape)
            }
        }
        .onAppear { isFocused = true }
        // A failed reply can be sent again at once.
        .onChange(of: phase) { if phase == .writing { isFocused = true } }
        .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    /// The plane turns into a ring, then into a checkmark.
    private var sendIcon: some View {
        // Not only faded: the arrow would vanish in its circle.
        let isIdle = phase == .writing && !canSend
        return ZStack {
            Circle().fill(Theme.surface).strokeBorder(Theme.hairline)
            Circle().fill(Theme.accent).opacity(isIdle ? 0 : 1)
            switch phase {
            case .writing: Image(systemName: "arrow.up").transition(.scale(scale: 0.4).combined(with: .opacity))
            case .sending: SendingRing().transition(.scale(scale: 0.4).combined(with: .opacity))
            case .sent: Image(systemName: "checkmark").transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(isIdle ? Theme.secondaryInk : Theme.onAccent)
        .frame(width: 27, height: 27)
        .contentShape(Circle())
        .animation(.spring(response: 0.32, dampingFraction: 0.7), value: phase)
        .animation(.easeOut(duration: 0.15), value: canSend)
    }
}

private struct SendingRing: View {
    @State private var isTurning = false

    var body: some View {
        Circle()
            .trim(from: 0, to: 0.7)
            .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .frame(width: 13, height: 13)
            .rotationEffect(.degrees(isTurning ? 360 : 0))
            .animation(.linear(duration: 0.8).repeatForever(autoreverses: false), value: isTurning)
            .onAppear { isTurning = true }
    }
}
