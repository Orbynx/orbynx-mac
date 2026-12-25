import OrbynxProtocol
import SwiftUI

/// The apps that have notifications, to show only those of one.
struct AppFilterBar: View {
    let apps: [NotificationApp]
    let total: Int
    let pictures: [String: NotificationPicture?]
    /// `nil` for all.
    @Binding var selection: String?
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil, title: "All", count: total) { EmptyView() }
                ForEach(apps) { item in
                    chip(item.id, title: item.app.name, count: item.count) {
                        AppIcon(app: item.app, picture: item.app.iconOrNil.flatMap { pictures[$0] ?? nil }, size: 18)
                    }
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 4)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: apps.map(\.id))
        }
        .scrollIndicators(.never)
    }

    private func chip(_ id: String?, title: String, count: Int, @ViewBuilder icon: () -> some View) -> some View {
        let isSelected = selection == id
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82)) { selection = isSelected ? nil : id }
        } label: {
            HStack(spacing: 7) {
                icon()
                Text(verbatim: title).lineLimit(1)
                Text("\(count)")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
                    .animation(.smooth(duration: 0.3), value: count)
                    .opacity(0.7)
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(isSelected ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 13)
            .frame(height: 32)
            .background {
                Capsule().fill(Theme.surface).strokeBorder(Theme.hairline)
                if isSelected { Capsule().fill(Theme.accent).matchedGeometryEffect(id: "selection", in: highlight) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
