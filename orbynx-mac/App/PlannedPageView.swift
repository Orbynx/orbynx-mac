import SwiftUI

/// The page of a feature that isn't built yet. It has no controls, because
/// none would do anything.
struct PlannedPageView: View {
    let page: DevicePage
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 22) {
            let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
            Image(systemName: page.symbol)
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 96, height: 96)
                .background(shape.fill(Theme.accentWash))
                .overlay(shape.strokeBorder(Theme.primary.opacity(0.10)))
                .accessibilityHidden(true)
            VStack(spacing: 8) {
                Text(page.title)
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.ink)
                Text(page.summary)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
            Text("Not available yet")
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryInk)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Capsule().fill(Theme.subtleSurface))
                .overlay(Capsule().strokeBorder(Theme.hairline))
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .entrance(appeared, delay: 0)
        .onAppear { appeared = true }
    }
}
