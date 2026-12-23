import SwiftUI

/// The top of the dashboard: which device this is, everything known about it,
/// its battery, and what can be done with it.
struct DeviceHero: View {
    let device: LinkedDevice
    var onRefresh: () -> Void
    var onRemove: () -> Void

    @State private var refreshes = 0

    private var isConnected: Bool { device.status == .connected }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 24) {
                title
                Spacer(minLength: 0)
                BatteryOrbit(battery: device.battery, isConnected: isConnected)
                    .padding(.trailing, 44)
                    .padding(.vertical, 6)
                    .id(device.id)
            }
            facts
            actions
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(background)
    }

    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return shape
            .fill(Theme.hero)
            .overlay(shape.fill(RadialGradient(
                colors: [Theme.highlight.opacity(0.28), .clear], center: UnitPoint(x: 0.88, y: 0.2), startRadius: 10, endRadius: 420
            )))
            .overlay(shape.strokeBorder(LinearGradient(
                colors: [.white.opacity(0.28), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom
            )))
            .shadow(color: Theme.primary.opacity(Theme.isDark ? 0.14 : 0.18), radius: Theme.isDark ? 30 : 20, y: 12)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 7) {
                StatusDot(status: device.status, color: isConnected ? Color(hex: 0x6EE7B7) : .white.opacity(0.8))
                Text(device.status.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .contentTransition(.opacity)
            }
            .padding(.horizontal, 11)
            .frame(height: 25)
            .background(Capsule().fill(.white.opacity(0.13)))

            VStack(alignment: .leading, spacing: 6) {
                Text(device.name)
                    .font(Theme.display(34))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(subtitle)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: device.status)
    }

    private var subtitle: String {
        switch device.status {
        case .connected: device.battery?.detail ?? "Encrypted session open"
        case .connecting: "Opening an encrypted session…"
        case .offline: "Open Orbynx on it to connect"
        case .removed: "This device no longer trusts this Mac"
        }
    }

    // MARK: - Facts

    private var facts: some View {
        VStack(alignment: .leading, spacing: 18) {
            Rectangle().fill(.white.opacity(0.16)).frame(height: 1)
            Grid(alignment: .topLeading, horizontalSpacing: 28, verticalSpacing: 18) {
                GridRow {
                    Fact(label: "Model", value: device.model)
                    Fact(label: "System", value: device.platform)
                    Fact(label: "Type", value: device.kind.title)
                }
                GridRow {
                    Fact(label: "Linked", value: date(device.pairedAt))
                    Fact(label: "Last connected", value: isConnected ? "Now" : device.lastConnectedAt.map(date) ?? "Not yet")
                    Fact(label: "Last seen", value: device.lastSeenText)
                }
            }
        }
    }

    private func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    // MARK: - Actions

    private var actions: some View {
        HStack(spacing: 10) {
            Button {
                refreshes += 1
                onRefresh()
            } label: {
                Label { Text("Refresh") } icon: {
                    Image(systemName: "arrow.clockwise")
                        .rotationEffect(.degrees(Double(refreshes) * 360))
                        .animation(.easeInOut(duration: 0.8), value: refreshes)
                }
            }
            .buttonStyle(HeroButtonStyle(isProminent: true))
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!isConnected)
            .help("Ask the device for its battery and screen time now")

            Button(action: onRemove) { Label("Remove Device…", systemImage: "trash") }
                .buttonStyle(HeroButtonStyle())
        }
    }
}

private struct Fact: View {
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A button on the hero's dark gradient.
private struct HeroButtonStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        HeroButton(configuration: configuration, isProminent: isProminent)
    }

    private struct HeroButton: View {
        let configuration: Configuration
        let isProminent: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(isProminent ? Theme.inkOnWhite : .white)
                .padding(.horizontal, 15)
                .frame(height: 34)
                .background(Capsule().fill(.white.opacity(isProminent ? (hovering ? 1 : 0.94) : (hovering ? 0.24 : 0.14))))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.18), value: hovering)
                .onHover { hovering = $0 && isEnabled }
        }
    }
}
