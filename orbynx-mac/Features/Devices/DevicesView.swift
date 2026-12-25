import OrbynxProtocol
import SwiftUI

/// The first screen: the devices linked to this Mac, and the way to link
/// another. Choosing one opens its dashboard.
struct DevicesView: View {
    let devices: [LinkedDevice]
    /// Set when the trusted-device store or this Mac's identity could not be read.
    var storageError: String?
    /// macOS does not let the app look for devices.
    var isNetworkBlocked = false
    var onOpen: (_ deviceId: String) -> Void
    var onLinkNewDevice: () -> Void

    @State private var appeared = false

    private let columns = [GridItem(.adaptive(minimum: 270, maximum: 420), spacing: 18)]

    var body: some View {
        if devices.isEmpty {
            NoDevicesView(storageError: storageError, onLinkNewDevice: onLinkNewDevice)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header.entrance(appeared, delay: 0)
                    if isNetworkBlocked { NetworkBlockedNotice() }
                    if let storageError {
                        NoticeView(title: "Orbynx can't link devices right now", message: storageError)
                    }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                        ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                            Button { onOpen(device.id) } label: { DeviceCard(device: device) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens its dashboard")
                                .entrance(appeared, delay: 0.08 + Double(index) * 0.06)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 1240)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
            .onAppear { appeared = true }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your devices")
                    .font(Theme.display(30))
                    .foregroundStyle(Theme.ink)
                Text("\(devices.count) linked · \(devices.count { $0.status == .connected }) connected")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
            }
            Spacer(minLength: 0)
            Button(action: onLinkNewDevice) { Label("Link New Device", systemImage: "plus") }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut("n", modifiers: .command)
        }
    }
}

// MARK: - Card

private struct DeviceCard: View {
    let device: LinkedDevice
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                DeviceTile(device: device, size: 48)
                Spacer()
                StatusPill(status: device.status)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(device.name)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("\(device.model) · \(device.platform)")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
            }
            .lineLimit(1)
            .padding(.top, 16)

            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 15)

            HStack(spacing: 6) {
                if device.status == .connected, let battery = device.battery {
                    BatteryGlyph(battery: battery)
                    Text("\(battery.level)%").fontWeight(.semibold).foregroundStyle(Theme.ink)
                    Text(battery.title)
                } else {
                    Text("Last seen: \(device.lastSeenText)")
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(hovering ? Theme.primary : Theme.tertiaryInk)
                    .offset(x: hovering ? 3 : 0)
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .foregroundStyle(Theme.secondaryInk)
            .frame(height: 16)
        }
        .padding(20)
        .cardStyle(elevated: hovering)
        .contentShape(Rectangle())
        .offset(y: hovering ? -2 : 0)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
    }
}

private struct StatusPill: View {
    let status: LinkedDevice.Status

    var body: some View {
        HStack(spacing: 7) {
            StatusDot(status: status)
            Text(status.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(status == .offline ? Theme.secondaryInk : status.color)
        }
        .padding(.horizontal, 10)
        .frame(height: 23)
        .background(Capsule().fill(status.color.opacity(Theme.isDark ? 0.16 : 0.10)))
    }
}

/// The device's symbol. Its border can show the battery level.
struct DeviceTile: View {
    let device: LinkedDevice
    var size: CGFloat = 42
    var showsLevel = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
        Image(systemName: device.kind.symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(Theme.accent)
            .frame(width: size, height: size)
            .background(shape.fill(Theme.accentWash))
            .overlay(shape.strokeBorder(Theme.primary.opacity(Theme.isDark ? 0.22 : 0.10)))
            .overlay {
                if let battery = device.battery, device.status == .connected {
                    shape
                        .inset(by: 1)
                        .trim(from: 0, to: CGFloat(battery.level) / 100)
                        .stroke(battery.color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90)) // It starts at the top.
                        .opacity(showsLevel ? 1 : 0)
                }
            }
            .accessibilityHidden(true)
    }
}

// MARK: - No devices

/// Before a device is linked, or when none can be.
struct NoDevicesView: View {
    /// Set when the trusted-device store or this Mac's identity could not be read.
    var storageError: String?
    var onLinkNewDevice: () -> Void
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 26) {
            if let storageError {
                NoticeView(title: "Orbynx can't link devices right now", message: storageError)
                    .frame(maxWidth: 520)
            } else {
                OrbitMark(size: 170)
                VStack(spacing: 8) {
                    Text("Link your phone to start")
                        .font(Theme.display(26))
                        .foregroundStyle(Theme.ink)
                    Text("Its battery and screen time appear here. The devices talk directly over your local network, end-to-end encrypted.")
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryInk)
                        .lineSpacing(3)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }
                Button(action: onLinkNewDevice) { Label("Link New Device", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .entrance(appeared, delay: 0)
        .onAppear { appeared = true }
    }
}

struct NetworkBlockedNotice: View {
    var body: some View {
        NoticeView(
            title: "Orbynx can't look for your devices",
            message: "Allow Orbynx in System Settings > Privacy & Security > Local Network."
        )
    }
}
