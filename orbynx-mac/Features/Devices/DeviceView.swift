import SwiftUI

/// The page of one linked device: what it is, whether it is there, and the
/// identity it is recognized by. Opened from its card.
struct DeviceView: View {
    let device: LinkedDevice
    /// Stops trusting the device. The page closes by itself then.
    var onRemove: () throws -> Void
    var onClose: () -> Void

    @State private var appeared = false
    @State private var isConfirmingRemoval = false
    @State private var removalError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onClose) {
                    Label("Devices", systemImage: "chevron.left")
                }
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Remove Device…") { isConfirmingRemoval = true }
                    .buttonStyle(SecondaryButtonStyle(isDestructive: true))
            }
            .padding(.horizontal, 44)
            .padding(.top, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                        .padding(.bottom, 12)
                        .entrance(appeared, delay: 0)
                    if device.status == .removed {
                        NoticeView(
                            title: "\(device.name) removed this Mac",
                            message: "To connect again, link it with a new code. Otherwise you can remove it here too."
                        )
                    }
                    HStack(alignment: .top, spacing: 18) {
                        InfoCard(title: "Device") {
                            InfoRow(label: "Name", value: device.name)
                            InfoRow(label: "Model", value: device.model)
                            InfoRow(label: "System", value: device.platform)
                            InfoRow(label: "Type", value: device.kind.title)
                        }
                        InfoCard(title: "Connection") {
                            InfoRow(label: "Last seen", value: device.lastSeenText)
                            InfoRow(label: "Last connected", value: lastConnected)
                            InfoRow(label: "Linked", value: date(device.pairedAt))
                        }
                    }
                    .entrance(appeared, delay: 0.07)
                    InfoCard(title: "Identity") {
                        InfoRow(label: "Device ID", value: device.id, font: Theme.mono)
                        InfoRow(label: "Fingerprint", value: device.fullFingerprint, font: Theme.mono)
                        Text("The fingerprint belongs to this device's key. It stays the same for as long as the device is linked.")
                            .font(Theme.caption)
                            .foregroundStyle(Theme.tertiaryInk)
                    }
                    .entrance(appeared, delay: 0.14)
                }
                .padding(.horizontal, 44)
                .padding(.vertical, 24)
                .frame(maxWidth: 1000, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
        }
        .onAppear { appeared = true }
        .alert("Remove \(device.name)?", isPresented: $isConfirmingRemoval) {
            Button("Remove", role: .destructive) {
                do { try onRemove() } catch { removalError = error.localizedDescription }
            }
            Button("Keep", role: .cancel) {}
        } message: {
            Text("This Mac will no longer trust it. You can link it again with a new code.")
        }
        .alert("The device couldn't be removed", isPresented: .constant(removalError != nil)) {
            Button("OK") { removalError = nil }
        } message: {
            Text(removalError ?? "")
        }
    }

    private var lastConnected: String {
        device.status == .connected ? "Now" : device.lastConnectedAt.map(date) ?? "Not yet"
    }

    private var header: some View {
        HStack(spacing: 18) {
            Image(systemName: device.kind.symbol)
                .font(.system(size: 27, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 66, height: 66)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accentWash))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.primary.opacity(0.10)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(device.name)
                    .font(Theme.display(28))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text("\(device.model) · \(device.platform)")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            StatusPill(status: device.status)
        }
    }

    private func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}

/// A titled card of rows.
private struct InfoCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(Theme.title)
                .foregroundStyle(Theme.ink)
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

private struct InfoRow: View {
    let label: String
    let value: String
    var font = Theme.body

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label)
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryInk)
                .frame(width: 100, alignment: .leading)
            Text(value)
                .font(font)
                .foregroundStyle(Theme.ink)
                .lineSpacing(4)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    DeviceView(
        device: LinkedDevice(
            id: "6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b", name: "Pixel 9 Pro", model: "Google Pixel 9 Pro",
            platform: "Android 16", kind: .phone,
            fingerprint: "66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925",
            pairedAt: .now, lastConnectedAt: nil, status: .connected
        ),
        onRemove: {},
        onClose: {}
    )
    .frame(width: 1040, height: 700)
}
