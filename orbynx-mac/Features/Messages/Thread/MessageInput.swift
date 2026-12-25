import OrbynxProtocol
import SwiftUI

/// The bar at the bottom, where an answer is written. Return sends it, and
/// Option-Return starts a new line.
struct MessageInput: View {
    @Bindable var thread: ConversationThread
    let isReady: Bool
    @FocusState private var isFocused: Bool

    private var canSend: Bool { isReady && thread.canSend }

    var body: some View {
        Group {
            if thread.number == nil {
                Label(
                    thread.conversation.recipients.count > 1 ? "Answer several people on the phone" : "This sender can't be answered",
                    systemImage: "nosign"
                )
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryInk)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
            } else {
                field
            }
        }
        .modifier(FloatingBar())
    }

    private var field: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(isReady ? "Text message" : "The phone isn't connected", text: $thread.draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.ink)
                .lineLimit(1...6)
                .focused($isFocused)
                .onSubmit { if canSend { thread.send() } }
                .padding(.vertical, 17)
            if thread.excess > 0 {
                Text(verbatim: "−\(thread.excess)")
                    .font(Theme.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.danger)
                    .padding(.bottom, 19)
                    .help("The text is too long")
            }
            SendButton(isEnabled: canSend) {
                thread.send()
                isFocused = true
            }
            .padding(.bottom, 10)
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.primary.opacity(isFocused ? 0.5 : 0))
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.15), value: isFocused)
        .onAppear { isFocused = true }
    }
}

private struct SendButton: View {
    let isEnabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.system(size: 14, weight: .bold))
                // Not only faded: the arrow would vanish in its circle.
                .foregroundStyle(isEnabled ? Theme.onAccent : Theme.secondaryInk)
                .frame(width: 32, height: 32)
                .background {
                    ZStack {
                        Circle().fill(Theme.subtleSurface).strokeBorder(Theme.hairline)
                        Circle().fill(Theme.accent).shadow(color: Theme.primary.opacity(0.3), radius: 7, y: 2).opacity(isEnabled ? 1 : 0)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!isEnabled)
        .scaleEffect(isEnabled && hovering ? 1.06 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.68), value: isEnabled)
        .animation(.easeOut(duration: 0.14), value: hovering)
        .onHover { hovering = $0 }
        .help("Send")
        .accessibilityLabel("Send")
    }
}
