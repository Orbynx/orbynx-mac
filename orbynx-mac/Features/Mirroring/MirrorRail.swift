import SwiftUI

/// What can be done while the screen is shown, next to the phone.
struct MirrorRail: View {
    /// `nil` while the screen isn't shown.
    let since: Date?
    let onStop: () -> Void
    /// Only for the phone's own window.
    var onPutBack: (() -> Void)?
    var onClose: (() -> Void)?
    static let width: CGFloat = 64

    var body: some View {
        VStack(spacing: 12) {
            if let since {
                time(since)
                Rectangle().fill(Theme.hairline).frame(width: 28, height: 1)
                StopButton(hasShortcut: onPutBack == nil, action: onStop)
            }
            if let onPutBack { RailButton(symbol: "pip.exit", label: "Put Back in Orbynx", action: onPutBack) }
            if let onClose { RailButton(symbol: "xmark", label: since == nil ? "Close" : "Stop and Close", action: onClose) }
        }
        .padding(.vertical, 14)
        .frame(width: Self.width)
        .cardStyle(cornerRadius: Self.width / 2, elevated: true)
    }

    private func time(_ since: Date) -> some View {
        VStack(spacing: 7) {
            StatusDot(status: .connected, color: Theme.danger)
                .padding(.top, 4)
            Text(since, style: .timer)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mirroring")
        .accessibilityValue(Text(since, style: .relative))
    }
}

private struct RailButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Theme.primary.opacity(hovering ? 0.16 : 0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct StopButton: View {
    /// The phone's own window never gets the keyboard.
    let hasShortcut: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(hovering ? .white : Theme.danger)
                .frame(width: 13, height: 13)
                .frame(width: 40, height: 40)
                .background(Circle().fill(hovering ? AnyShapeStyle(Color(hex: 0xD93A45)) : AnyShapeStyle(Theme.danger.opacity(0.13))))
                .contentShape(Circle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .keyboardShortcut(hasShortcut ? KeyboardShortcut(".", modifiers: .command) : nil)
        .help(hasShortcut ? "Stop Mirroring (⌘.)" : "Stop Mirroring")
        .accessibilityLabel("Stop Mirroring")
    }
}
