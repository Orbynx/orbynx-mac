import SwiftUI

/// A small round button with a symbol.
struct RoundButton: View {
    let symbol: String
    let label: String
    let isEnabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.surface).shadow(color: Theme.shadow(hovering && isEnabled ? 0.14 : 0.06), radius: 4, y: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
