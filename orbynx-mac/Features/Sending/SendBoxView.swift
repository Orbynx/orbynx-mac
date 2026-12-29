import SwiftUI

/// The content of `SendBoxPanel`.
struct SendBoxPanelView: View {
    let panel: SendBoxPanel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            if panel.isOpen {
                SendBoxView(
                    box: panel.box, received: panel.received, isTargeted: panel.isTargeted, onPick: panel.pickFiles, onOpenApp: panel.openApp, onClose: panel.close
                )
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { panel.cardMoved(to: $0) }
                .padding(.horizontal, SendBoxPanel.margin)
                .padding(.top, 8)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94, anchor: .top)))
            }
        }
        .ignoresSafeArea()
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.84), value: panel.isOpen)
        .environment(\.colorScheme, Theme.isDark ? .dark : .light)
    }
}

/// The box: files on top, then who gets them, then what is on its way in both directions.
struct SendBoxView: View {
    let box: SendBox
    let received: ReceivedFiles
    let isTargeted: Bool
    let onPick: () -> Void
    let onOpenApp: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            top
            BoxContent(box: box, isTargeted: isTargeted, onPick: onPick)
            BoxDevices(box: box)
            if !box.files.isEmpty, let device = box.device {
                Button(action: box.send) {
                    HStack(spacing: 7) {
                        Image(systemName: "paperplane.fill").font(.system(size: 11.5))
                        Text(verbatim: "Send to \(device.name)").lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!box.canSend)
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
            if !box.sendings.isEmpty {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                SendingList(box: box)
            }
            if !received.groups.isEmpty {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                IncomingList(received: received)
            }
        }
        .padding(14)
        .frame(width: SendBoxPanel.width)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.raised)
                // Small: clicks on a shadow would not reach the app behind it.
                .shadow(color: .black.opacity(Theme.isDark ? 0.5 : 0.22), radius: 12, y: 5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(isTargeted ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.edge), lineWidth: isTargeted ? 2 : 1)
        )
        .animation(.smooth(duration: 0.26), value: box.files)
        .animation(.smooth(duration: 0.26), value: box.sendings.map(\.id))
        .animation(.smooth(duration: 0.26), value: received.groups.map(\.id))
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Send files to a phone")
    }

    private var top: some View {
        HStack(spacing: 7) {
            Button(action: onOpenApp) {
                HStack(spacing: 7) {
                    OrbitMark(size: 18, animated: false)
                    Text("Send files")
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold))
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.secondaryInk)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Orbynx")
            Spacer(minLength: 0)
            BoxButton(symbol: "xmark", label: box.sendings.contains { !$0.state.isOver } ? "Close. Sending goes on." : "Close", action: onClose)
        }
    }
}

/// A small round button.
private struct BoxButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(Theme.secondaryInk)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// What the user collected, or where to drop it.
private struct BoxContent: View {
    let box: SendBox
    let isTargeted: Bool
    let onPick: () -> Void

    var body: some View {
        if box.files.isEmpty {
            Button(action: onPick) { empty }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose files")
        } else {
            VStack(spacing: 8) {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 8) {
                        ForEach(box.files) { file in
                            BoxFileTile(file: file) { box.remove(file.id) }
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        }
                    }
                    .padding(8)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Two rows, and a part of the third to show that there is more.
                .frame(height: box.files.count <= 3 ? 104 : box.files.count <= 6 ? 200 : 226)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(isTargeted ? Theme.primary.opacity(0.1) : Theme.subtleSurface))
                HStack(spacing: 6) {
                    Text(verbatim: box.summary).foregroundStyle(Theme.secondaryInk).monospacedDigit()
                    Spacer(minLength: 0)
                    Button("Clear", action: box.clear).buttonStyle(.plain).foregroundStyle(Theme.secondaryInk)
                    BoxButton(symbol: "plus", label: "Add files", action: onPick)
                }
                .font(.system(size: 11.5, weight: .medium))
                .padding(.horizontal, 4)
            }
        }
    }

    private var empty: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 9) {
            Image(systemName: isTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Theme.accent)
                .contentTransition(.symbolEffect(.replace))
                .scaleEffect(isTargeted ? 1.12 : 1)
            VStack(spacing: 3) {
                Text(isTargeted ? "Let go to add" : "Drop files here")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("or click to choose them")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondaryInk)
                    .opacity(isTargeted ? 0 : 1)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 168)
        .background(shape.fill(isTargeted ? Theme.primary.opacity(0.1) : Theme.subtleSurface))
        .overlay(shape.strokeBorder(isTargeted ? Theme.primary : Theme.tertiaryInk.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [6, 5])))
        .contentShape(shape)
    }
}

/// One file or folder in the box.
private struct BoxFileTile: View {
    let file: BoxFile
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 5) {
            BoxThumbnail(file: file, size: 58)
            Text(verbatim: file.entry.displayName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.primary.opacity(hovering ? 0.08 : 0)))
        .overlay(alignment: .topTrailing) {
            // Never partly transparent: always there for VoiceOver, and drawn only under the pointer.
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 15))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(hovering ? Theme.surface : .clear, hovering ? Theme.secondaryInk : .clear)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(3)
            .help("Remove from the box")
            .accessibilityLabel("Remove \(file.entry.displayName)")
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(Text(verbatim: file.entry.displayName))
    }
}

/// Who can get the files.
private struct BoxDevices: View {
    let box: SendBox

    var body: some View {
        let devices = box.devices
        if devices.isEmpty {
            Text("Link a phone in Orbynx first.")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.secondaryInk)
                .padding(.horizontal, 4)
        } else {
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(devices) { device in
                        BoxDeviceRow(device: device, readiness: box.readiness(of: device), isPicked: device.id == box.device?.id) { box.pick(device.id) }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(devices.count, 3)) * 48 - 4)
        }
    }
}

private struct BoxDeviceRow: View {
    let device: LinkedDevice
    let readiness: SendBox.Readiness
    let isPicked: Bool
    let onPick: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        Button(action: onPick) {
            HStack(spacing: 10) {
                Image(systemName: device.kind.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(readiness == .ready ? Theme.primary : Theme.tertiaryInk)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Theme.primary.opacity(0.1)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: device.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(readiness.text(for: device))
                        .font(.system(size: 11))
                        .foregroundStyle(readiness == .ready ? Theme.success : readiness == .outdated ? Theme.warning : Theme.secondaryInk)
                }
                Spacer(minLength: 0)
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(isPicked ? Theme.primary : Theme.tertiaryInk.opacity(0.6))
            }
            .padding(.horizontal, 9)
            .frame(height: 44)
            .background(shape.fill(isPicked ? Theme.primary.opacity(0.09) : hovering ? Theme.subtleSurface : .clear))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

#Preview {
    SendBoxView(
        box: SendBox(source: .init(devices: { [] }, session: { _ in nil }, offer: { _, _ in .offline })),
        received: ReceivedFiles(), isTargeted: false, onPick: {}, onOpenApp: {}, onClose: {}
    )
    .padding(40)
}
