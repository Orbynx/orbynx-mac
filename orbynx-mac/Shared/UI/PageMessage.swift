import SwiftUI

/// Fills a page that has nothing else to show, and says why.
struct PageMessage: View {
    let symbol: String
    let title: String
    let detail: String
    var onTryAgain: (() -> Void)?

    var body: some View {
        VStack(spacing: 18) {
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 80, height: 80)
                .background(shape.fill(Theme.accentWash))
                .overlay(shape.strokeBorder(Theme.primary.opacity(0.10)))
                .accessibilityHidden(true)
            VStack(spacing: 7) {
                Text(title)
                    .font(Theme.display(20))
                    .foregroundStyle(Theme.ink)
                Text(detail)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(3)
                    .frame(maxWidth: 380)
            }
            .multilineTextAlignment(.center)
            if let onTryAgain { Button("Try Again", action: onTryAgain).buttonStyle(PrimaryButtonStyle()) }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
