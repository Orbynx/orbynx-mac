import SwiftUI

/// Lets the user browse every palette in a live preview and switch to it.
/// The choice applies right away and is saved by `ThemeStore`.
struct ThemeGalleryView: View {
    let store: ThemeStore
    var onDone: () -> Void

    private let columns = [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Themes")
                        .font(Theme.display(24))
                        .foregroundStyle(Theme.ink)
                    Text("Pick the look of Orbynx. It changes right away and stays after you quit.")
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryInk)
                }
                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }

            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(ThemePalette.all) { palette in
                    ThemeCard(palette: palette, selected: palette == store.palette) {
                        withAnimation(.easeInOut(duration: 0.45)) { store.select(palette) }
                    }
                }
            }
        }
        .padding(28)
        .frame(width: 660)
        .background(Theme.canvas)
        .preferredColorScheme(.light)
    }
}

/// A miniature of the app drawn in one palette.
private struct ThemeCard: View {
    let palette: ThemePalette
    let selected: Bool
    var onSelect: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 0) {
                preview
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(palette.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(palette.ink)
                        Text(palette.summary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.secondaryInk)
                    }
                    Spacer()
                    HStack(spacing: -4) {
                        ForEach([palette.primary, palette.highlight, palette.wash], id: \.self) { color in
                            Circle()
                                .fill(color)
                                .frame(width: 16, height: 16)
                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        }
                    }
                }
                .padding(14)
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.canvas)
                    .shadow(color: palette.primary.opacity(selected || hovering ? 0.14 : 0.04), radius: selected || hovering ? 18 : 6, y: selected || hovering ? 8 : 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? palette.primary : Theme.hairline, lineWidth: selected ? 2 : 1)
            )
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(palette.gradient))
                        .padding(10)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .scaleEffect(hovering && !selected ? 1.01 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: hovering)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: selected)
        .accessibilityLabel("\(palette.name) theme")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var preview: some View {
        HStack(spacing: 14) {
            OrbitMark(size: 62, animated: selected || hovering, palette: palette)

            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.wash)
                        .frame(width: 22, height: 22)
                        .overlay(
                            Image(systemName: "smartphone")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.gradient)
                        )
                    Text("Pixel 9 Pro")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Spacer(minLength: 0)
                    Circle().fill(Theme.success).frame(width: 6, height: 6)
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.canvas))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.hairline))

                HStack(spacing: 4) {
                    Image(systemName: "plus").font(.system(size: 8.5, weight: .bold))
                    Text("Link New Device").font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(palette.gradient))
                .shadow(color: palette.primary.opacity(0.25), radius: 5, y: 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 17, topTrailingRadius: 17, style: .continuous)
                .fill(LinearGradient(colors: [palette.wash.opacity(0.9), palette.wash.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .padding([.top, .horizontal], 1)
    }
}

#Preview {
    ThemeGalleryView(store: ThemeStore(defaults: UserDefaults(suiteName: "preview")!), onDone: {})
}
