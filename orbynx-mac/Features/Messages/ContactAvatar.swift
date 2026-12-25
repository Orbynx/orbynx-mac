import OrbynxProtocol
import SwiftUI

/// A round picture for someone: their initials, or a symbol for a number
/// without a name and for several people.
struct ContactAvatar: View {
    let name: String?
    var isGroup = false
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let initials = isGroup ? nil : Self.initials(of: name) {
                Text(verbatim: initials).font(.system(size: size * 0.36, weight: .semibold))
            } else {
                Image(systemName: isGroup ? "person.2.fill" : "person.fill").font(.system(size: size * 0.4, weight: .medium))
            }
        }
        .foregroundStyle(tint)
        .frame(width: size, height: size)
        .background {
            Circle()
                .fill(Theme.surface)
                .overlay(Circle().fill(LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom)))
                .overlay(Circle().strokeBorder(tint.opacity(0.22)))
        }
        .accessibilityHidden(true)
    }

    /// One of the colors of the theme, always the same for the same name.
    private var tint: Color {
        let colors = [Theme.primary, Theme.secondary, Theme.highlight]
        guard !isGroup, let name else { return Theme.primary }
        // A light theme's highlight can be too bright for text on white.
        let color = colors[Self.number(for: name) % colors.count]
        return Theme.isDark ? color : color.mix(with: Theme.ink, by: 0.3)
    }

    /// Not `hashValue`, which is another one after each launch.
    static func number(for name: String) -> Int { name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } }

    /// Such as "MC" for Maya Chen. `nil` if there is no letter.
    static func initials(of name: String?) -> String? {
        let words = (name ?? "").split(whereSeparator: \.isWhitespace).filter { $0.first?.isLetter == true }
        guard let first = words.first?.first else { return nil }
        let last = words.count > 1 ? words.last?.first : nil
        return ([first] + [last].compactMap(\.self)).map { $0.uppercased() }.joined()
    }
}

extension ContactAvatar {
    init(_ conversation: Conversation, size: CGFloat = 40) {
        let first = conversation.recipients.first
        // A sender such as a bank has a name instead of a number.
        self.init(name: first?.nameOrNil ?? first?.number, isGroup: conversation.recipients.count > 1, size: size)
    }
}
