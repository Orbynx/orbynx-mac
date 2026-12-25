import OrbynxProtocol
import SwiftUI

/// The picture of the sender with the app's icon on its corner, or only the
/// app's icon. Without a picture, the app's first letter.
struct NotificationIcon: View {
    let app: PhoneNotification.App
    let icon: NotificationPicture?
    let avatar: NotificationPicture?

    var body: some View {
        if let avatar {
            Image(decorative: avatar.image, scale: 2)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: 42, height: 42)
                .clipShape(Circle())
                .overlay(alignment: .bottomTrailing) {
                    AppIcon(app: app, picture: icon, size: 19)
                        .padding(1.5)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.surface))
                        .offset(x: 5, y: 4)
                }
        } else {
            AppIcon(app: app, picture: icon, size: 42)
        }
    }
}

struct AppIcon: View {
    let app: PhoneNotification.App
    let picture: NotificationPicture?
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        Group {
            if let picture {
                Image(decorative: picture.image, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .clipShape(shape)
            } else {
                Text(verbatim: app.name.prefix(1).uppercased())
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: size, height: size)
                    .background(shape.fill(Theme.accentWash))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension NotificationPicture.Tint {
    /// Mixed into the palette, so that the page looks alive without leaving the theme.
    var color: Color { Color(red: red, green: green, blue: blue).mix(with: Theme.primary, by: 0.25) }
}
