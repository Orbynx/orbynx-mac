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

            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        group("Dark", palettes: ThemePalette.all.filter(\.isDark))
                        group("Light", palettes: ThemePalette.all.filter { !$0.isDark })
                    }
                    .padding(.horizontal, 28)
                    .padding(.bottom, 28)
                    .padding(.top, 4)
                }
                .scrollIndicators(.never)
                // The current one may be further down.
                .onAppear { scroll.scrollTo(store.palette.id, anchor: .center) }
            }
            .padding(.horizontal, -28) // Room for the shadows.
        }
        .padding([.top, .horizontal], 28)
        .frame(width: 660, height: 600)
        .background(Backdrop())
        .preferredColorScheme(Theme.isDark ? .dark : .light)
    }

    private func group(_ title: String, palettes: [ThemePalette]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(Theme.title)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(palettes) { palette in
                    ThemeCard(palette: palette, selected: palette == store.palette) {
                        withAnimation(.easeInOut(duration: 0.45)) { store.select(palette) }
                    }
                }
            }
        }
    }
}

/// A miniature of the app drawn in one palette, whatever the current one is.
private struct ThemeCard: View {
    let palette: ThemePalette
    let selected: Bool
    var onSelect: () -> Void

    @State private var hovering = false

    private var tones: ThemeTones { palette.tones }
    private var stands: Bool { selected || hovering }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 0) {
                preview
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(palette.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8, weight: .heavy))
                                    .foregroundStyle(tones.onAccent)
                                    .frame(width: 17, height: 17)
                                    .background(Circle().fill(palette.gradient))
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                        .frame(height: 18)
                        Text(palette.summary)
                            .font(.system(size: 11.5))
                            .foregroundStyle(tones.secondaryInk)
                    }
                    Spacer()
                    HStack(spacing: -4) {
                        ForEach([palette.primary, palette.highlight, palette.wash], id: \.self) { color in
                            Circle()
                                .fill(color)
                                .frame(width: 16, height: 16)
                                .overlay(Circle().strokeBorder(tones.surface, lineWidth: 1.5))
                        }
                    }
                }
                .padding(14)
            }
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(tones.surface)
                    .shadow(color: palette.primary.opacity(stands ? (tones.isDark ? 0.3 : 0.14) : 0.04), radius: stands ? 18 : 6, y: stands ? (tones.isDark ? 0 : 8) : 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? palette.primary : tones.hairline, lineWidth: selected ? 2 : 1)
            )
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
                    Circle().fill(tones.success).frame(width: 6, height: 6)
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tones.surface))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(tones.hairline))

                HStack(spacing: 4) {
                    Image(systemName: "plus").font(.system(size: 8.5, weight: .bold))
                    Text("Link New Device").font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(tones.onAccent)
                .padding(.horizontal, 10)
                .frame(height: 22)
                .background(Capsule().fill(palette.gradient))
                .shadow(color: palette.primary.opacity(0.25), radius: 5, y: 2)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Group {
                if palette.isDark {
                    Backdrop(palette: palette)
                } else {
                    LinearGradient(colors: [palette.wash.opacity(0.9), palette.wash.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 17, topTrailingRadius: 17, style: .continuous))
        )
        .padding([.top, .horizontal], 1)
    }
}

#Preview {
    ThemeGalleryView(store: ThemeStore(defaults: UserDefaults(suiteName: "preview")!), onDone: {})
}
