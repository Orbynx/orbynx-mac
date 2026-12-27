import SwiftUI

/// The Clipboard page of one linked device: whether sync works, the switch for
/// it, and the last text that arrived.
struct ClipboardView: View {
    let device: LinkedDevice
    let sync: ClipboardSync
    /// Whether the phone shares its clipboard. `nil` until it says so.
    let access: Bool?
    var onTurn: (_ on: Bool) -> Void

    @State private var appeared = false
    /// The phone is connected, but said nothing about its clipboard.
    @State private var isOutdated = false

    private var isConnected: Bool { device.status == .connected }
    private var isOn: Bool { sync.isOn(device.id) }
    private var status: ClipboardStatus {
        ClipboardStatus(isOn: isOn, isConnected: isConnected, access: access, isOutdated: isOutdated)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Clipboard")
                        .font(Theme.display(26))
                        .foregroundStyle(Theme.ink)
                    Text(verbatim: "Copy on \(device.name) and paste on this Mac.")
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryInk)
                }
                .entrance(appeared, delay: 0)
                statusCard.entrance(appeared, delay: 0.05)
                if let item = sync.last(from: device.id) {
                    ClipboardItemCard(item: item) { sync.place(from: device.id) }
                        .transition(.opacity.combined(with: .offset(y: 8)))
                }
                Text("Only text and links are sent, encrypted and directly between your devices. Passwords that an app marks as sensitive stay on the phone. Orbynx doesn't save what you copy.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.tertiaryInk)
                    .lineSpacing(3)
                    .padding(.horizontal, 4)
                    .entrance(appeared, delay: 0.1)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
            .animation(.smooth(duration: 0.3), value: status)
            .animation(.smooth(duration: 0.3), value: sync.last(from: device.id))
        }
        .scrollBounceBehavior(.basedOnSize)
        .onAppear { appeared = true }
        .task(id: isOn && isConnected && access == nil) {
            isOutdated = false
            guard isOn, isConnected, access == nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { isOutdated = true }
        }
    }

    private var statusCard: some View {
        HStack(spacing: 16) {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            Image(systemName: status.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(color)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 52, height: 52)
                .background(shape.fill(color.opacity(0.12)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(status.title)
                    .font(Theme.title)
                    .foregroundStyle(Theme.ink)
                Text(verbatim: status.detail(deviceName: device.name))
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            Toggle("Clipboard sync", isOn: Binding(get: { isOn }, set: onTurn))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Theme.primary)
        }
        .padding(20)
        .cardStyle(elevated: true)
    }

    private var color: Color {
        switch status {
        case .on: Theme.success
        case .noAccess, .outdated: Theme.warning
        case .off, .offline, .waiting: Theme.secondaryInk
        }
    }
}

/// The last text of a phone, and whether this Mac's clipboard got it.
private struct ClipboardItemCard: View {
    let item: ClipboardSync.Item
    let onCopy: () -> Void

    /// Enough to recognize it. Laying out all of it would be slow.
    private static let previewLength = 1_200

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Last copied on the phone")
                        .font(Theme.title)
                        .foregroundStyle(Theme.ink)
                    HStack(spacing: 5) {
                        Text(item.copiedAt, format: .dateTime.day().month().hour().minute())
                        if let note { Text(verbatim: "· \(note)") }
                    }
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryInk)
                }
                Spacer(minLength: 0)
                if !item.isPlaced, !item.isTooLong {
                    Button("Copy", action: onCopy).buttonStyle(SecondaryButtonStyle())
                }
            }
            if !item.isTooLong {
                // From the phone: no Markdown, no links.
                Text(verbatim: String(item.text.prefix(Self.previewLength)))
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(3)
                    .lineLimit(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.subtleSurface))
            }
        }
        .padding(20)
        .cardStyle()
    }

    private var note: String? {
        if item.isTooLong { return "Too long to send" }
        return item.isPlaced ? "Put on this Mac's clipboard" : "Not on this Mac's clipboard, because it was copied while the phone was away"
    }
}
