import SwiftUI

/// Something the user should know or fix.
struct NoticeView: View {
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Theme.warning)
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(Theme.title)
                    .foregroundStyle(Theme.ink)
                Text(message)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .cardStyle()
    }
}
