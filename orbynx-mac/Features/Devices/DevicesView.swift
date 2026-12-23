import SwiftUI

/// Home screen: the devices linked to this Mac, and the way to link another.
struct DevicesView: View {
    let devices: [LinkedDevice]
    /// Set when the trusted-device store could not be opened or read.
    var storageError: String? = nil
    /// macOS does not let the app look for devices.
    var isNetworkBlocked = false
    var onOpen: (LinkedDevice) -> Void
    var onLinkNewDevice: () -> Void

    @State private var appeared = false

    private let columns = [GridItem(.adaptive(minimum: 270, maximum: 420), spacing: 18)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                    .entrance(appeared, delay: 0)

                if isNetworkBlocked {
                    NoticeView(
                        title: "Orbynx can't look for your devices",
                        message: "Allow Orbynx in System Settings > Privacy & Security > Local Network."
                    )
                }
                if let storageError {
                    NoticeView(title: "Orbynx can't link devices right now", message: storageError)
                        .entrance(appeared, delay: 0.1)
                } else if devices.isEmpty {
                    EmptyDevicesView(onLinkNewDevice: onLinkNewDevice)
                        .entrance(appeared, delay: 0.1)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                            Button { onOpen(device) } label: { DeviceCard(device: device) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Shows details")
                                .entrance(appeared, delay: 0.12 + Double(index) * 0.07)
                        }
                    }
                }
            }
            .padding(.horizontal, 44)
            .padding(.top, 18)
            .padding(.bottom, 40)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.never)
        .onAppear { appeared = true }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Your devices")
                    .font(Theme.display(32))
                    .foregroundStyle(Theme.ink)
                Text("Devices linked to this Mac. They talk directly over your local network, end-to-end encrypted, with no cloud in between.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(3)
                    .frame(maxWidth: 460, alignment: .leading)
                if !devices.isEmpty {
                    summary.padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
            Button(action: onLinkNewDevice) {
                Label("Link New Device", systemImage: "plus")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut("n", modifiers: .command)
        }
    }

    private var summary: some View {
        let connected = devices.count { $0.status == .connected }
        return HStack(spacing: 8) {
            SummaryChip(text: "\(devices.count) linked", color: Theme.primary)
            SummaryChip(text: "\(connected) connected", color: Theme.success)
        }
    }
}

private struct SummaryChip: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryInk)
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Capsule().fill(Theme.subtleSurface))
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }
}

// MARK: - Device card

private struct DeviceCard: View {
    let device: LinkedDevice
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Theme.accentWash)
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(Theme.primary.opacity(0.10))
                    Image(systemName: device.kind.symbol)
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                .frame(width: 46, height: 46)

                Spacer()
                StatusPill(status: device.status)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(device.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("\(device.model) · \(device.platform)")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineLimit(1)
            }
            .padding(.top, 16)

            Rectangle()
                .fill(Theme.hairline)
                .frame(height: 1)
                .padding(.vertical, 16)

            HStack(alignment: .top) {
                MetaItem(label: "Fingerprint") {
                    Text(device.shortFingerprint)
                        .font(Theme.mono)
                        .foregroundStyle(Theme.ink.opacity(0.8))
                }
                Spacer()
                MetaItem(label: "Last seen", alignment: .trailing) {
                    Text(device.lastSeenText)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.ink.opacity(0.8))
                }
            }
        }
        .padding(20)
        .cardStyle(elevated: hovering)
        .offset(y: hovering ? -2 : 0)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
    }
}

private struct MetaItem<Content: View>: View {
    let label: String
    var alignment: HorizontalAlignment = .leading
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: alignment, spacing: 5) {
            Text(label.uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.tertiaryInk)
            content
        }
    }
}

struct StatusPill: View {
    let status: LinkedDevice.Status

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if status == .connected { PulsingRing(color: color) }
                Circle().fill(color).frame(width: 7, height: 7)
            }
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Capsule().fill(color.opacity(0.09)))
    }

    private var title: String {
        switch status {
        case .connected: "Connected"
        case .connecting: "Connecting"
        case .offline: "Offline"
        case .removed: "Removed on phone"
        }
    }

    private var color: Color {
        switch status {
        case .connected: Theme.success
        case .connecting: Theme.primary
        case .offline: Theme.tertiaryInk
        case .removed: Theme.warning
        }
    }
}

/// Its own view, so that it starts whenever a device becomes connected.
private struct PulsingRing: View {
    let color: Color
    @State private var pulse = false

    var body: some View {
        Circle()
            .fill(color.opacity(0.35))
            .frame(width: 7, height: 7)
            .scaleEffect(pulse ? 2.4 : 1)
            .opacity(pulse ? 0 : 1)
            .onAppear {
                withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
            }
    }
}

// MARK: - Empty state

private struct EmptyDevicesView: View {
    var onLinkNewDevice: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            OrbitMark(size: 110)
            VStack(spacing: 6) {
                Text("No devices yet")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("Link your Android phone to start. It takes a few seconds.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
            }
            Button("Link New Device", action: onLinkNewDevice)
                .buttonStyle(PrimaryButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
        .cardStyle(cornerRadius: 22)
    }
}

// MARK: - Notice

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

// MARK: - Entrance animation

extension View {
    /// Fades and lifts the view in once `visible` turns true.
    func entrance(_ visible: Bool, delay: Double) -> some View {
        modifier(EntranceModifier(visible: visible, delay: delay))
    }
}

private struct EntranceModifier: ViewModifier {
    let visible: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .offset(y: visible || reduceMotion ? 0 : 16)
            .animation(.spring(response: 0.6, dampingFraction: 0.86).delay(delay), value: visible)
    }
}

#Preview("Devices") {
    @Previewable @State var store: TrustedDeviceStore = {
        let store = try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
        for (id, name, model, kind) in [
            ("android-preview-1", "Pixel 9 Pro", "Google Pixel 9 Pro", LinkedDevice.Kind.phone),
            ("android-preview-2", "Galaxy Tab S10", "Samsung Galaxy Tab S10+", .tablet),
        ] {
            try! store.addTrustedDevice(
                id: id,
                details: DeviceDetails(name: name, model: model, operatingSystem: "Android 16", kind: kind),
                publicKey: Data((0..<32).map { _ in UInt8.random(in: 0...255) })
            )
        }
        return store
    }()
    DevicesView(devices: store.devices, onOpen: { _ in }, onLinkNewDevice: {})
        .frame(width: 1000, height: 640)
        .background(.white)
}

#Preview("Empty") {
    DevicesView(devices: [], onOpen: { _ in }, onLinkNewDevice: {})
        .frame(width: 1000, height: 640)
        .background(.white)
}

#Preview("Network blocked") {
    DevicesView(devices: [], isNetworkBlocked: true, onOpen: { _ in }, onLinkNewDevice: {})
        .frame(width: 1000, height: 640)
        .background(.white)
}

#Preview("Storage error") {
    DevicesView(devices: [], storageError: "The file couldn't be opened.", onOpen: { _ in }, onLinkNewDevice: {})
        .frame(width: 1000, height: 640)
        .background(.white)
}
