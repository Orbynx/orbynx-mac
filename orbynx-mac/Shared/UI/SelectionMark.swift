import SwiftUI

/// The round mark that selects something.
///
/// Quiet until it matters. By its color, not with `opacity`: a button that is
/// partly transparent lets clicks through to what is below, which would open it.
struct SelectionMark: View {
    let isSelected: Bool
    let isProminent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(isSelected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.surface))
                Circle().strokeBorder(isSelected ? .clear : isProminent ? Theme.tertiaryInk : Theme.hairline, lineWidth: 1.5)
                Image(systemName: "checkmark")
                    .font(.system(size: 9.5, weight: .heavy))
                    .foregroundStyle(Theme.onAccent)
                    .scaleEffect(isSelected ? 1 : 0.3)
                    .opacity(isSelected ? 1 : 0)
            }
            .frame(width: 20, height: 20)
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}
