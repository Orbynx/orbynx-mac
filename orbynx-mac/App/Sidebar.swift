import OrbynxProtocol
import SwiftUI

/// The left side of the window: the logo, which opens and closes the sidebar,
/// the list of devices, and the pages of the device being shown. Closed, it is
/// a narrow rail of icons.
///
/// Everything keeps its place when it closes: the text fades and the right side
/// is cut off. So the animation has nothing to lay out again.
struct Sidebar: View {
    let devices: [LinkedDevice]
    /// The device being shown. `nil` on the list of devices.
    let device: LinkedDevice?
    /// `nil` while something else is shown.
    let page: DevicePage?
    /// The notifications of `device`.
    var inbox: NotificationInbox?
    /// The screen of `device`.
    var mirror: ScreenMirror?
    /// The calls of `device`.
    var line: PhoneLine?
    @Binding var isOpen: Bool
    var onOpenDevices: () -> Void
    var onSelectDevice: (_ id: String) -> Void
    var onSelectPage: (DevicePage) -> Void
    var onLinkNewDevice: () -> Void
    var onExploreThemes: () -> Void

    @State private var showsDevices = false
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let openWidth: CGFloat = 268
    /// The rail is as wide as the window controls above it.
    static let closedWidth: CGFloat = 84
    fileprivate static let margin: CGFloat = 14

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LogoButton(isOpen: isOpen, isSidebarHovered: hovering, action: toggle)
                .padding(.bottom, 16)

            SidebarRow(title: "Devices", symbol: "square.stack", isOpen: isOpen, isSelected: device == nil, action: onOpenDevices)
                .keyboardShortcut("0", modifiers: .command)

            if let device {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        DeviceSwitcher(
                            device: device, others: devices.filter { $0.id != device.id }, isOpen: isOpen, showsDevices: $showsDevices,
                            onOpenSidebar: toggle, onSelectDevice: onSelectDevice, onLinkNewDevice: onLinkNewDevice
                        )
                        .padding(.bottom, 12)
                        // ⌘1 to ⌘9: a tenth page would need another shortcut.
                        ForEach(Array(DevicePage.allCases.enumerated()), id: \.element) { index, item in
                            SidebarRow(
                                title: item.title, symbol: item.symbol, isOpen: isOpen, isSelected: page == item,
                                isPlanned: !item.isAvailable, inbox: item == .notifications ? inbox : nil,
                                mirror: item == .mirroring ? mirror : nil, line: item == .calls ? line : nil
                            ) { onSelectPage(item) }
                                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                        }
                    }
                    .padding(.horizontal, Self.margin)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .padding(.horizontal, -Self.margin) // Room for the shadows.
                .transition(.opacity)
            } else {
                Spacer(minLength: 0)
            }

            SidebarRow(title: "Themes", symbol: "paintpalette", isOpen: isOpen, action: onExploreThemes)
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .padding(.top, 6)
        }
        .padding(.horizontal, Self.margin)
        .padding(.top, 46) // clear the window controls
        .padding(.bottom, 14)
        .frame(width: isOpen ? Self.openWidth : Self.closedWidth, alignment: .leading)
        .frame(maxHeight: .infinity)
        .background {
            ZStack {
                Theme.canvas
                LinearGradient(
                    colors: [Theme.palette.wash.opacity(0.75), Theme.isDark ? Theme.surface.opacity(0.7) : Theme.subtleSurface],
                    startPoint: .top, endPoint: .center
                )
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea() }
        .clipped()
        .onHover { hovering = $0 }
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.38)) {
            isOpen.toggle()
            if !isOpen { showsDevices = false }
        }
    }
}

private extension View {
    /// Lays out a row for the open sidebar, and cuts it to what is visible.
    func sidebarWidth(isOpen: Bool) -> some View {
        frame(width: Sidebar.openWidth - 2 * Sidebar.margin, alignment: .leading)
            .frame(width: (isOpen ? Sidebar.openWidth : Sidebar.closedWidth) - 2 * Sidebar.margin, alignment: .leading)
            .clipped()
    }

    /// Fades with the sidebar. Gone before the edge reaches it.
    func onlyWhenOpen(_ isOpen: Bool) -> some View {
        opacity(isOpen ? 1 : 0)
            .animation(isOpen ? .easeOut(duration: 0.24).delay(0.08) : .easeOut(duration: 0.12), value: isOpen)
            .accessibilityHidden(!isOpen)
    }
}

// MARK: - Logo

/// Closed, it turns into the icon that opens the sidebar while the pointer is
/// over the rail.
private struct LogoButton: View {
    let isOpen: Bool
    let isSidebarHovered: Bool
    let action: () -> Void
    @State private var hovering = false

    private var showsOpenIcon: Bool { !isOpen && isSidebarHovered }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                ZStack {
                    OrbitMark(size: 40, animated: hovering && isOpen)
                        .opacity(showsOpenIcon ? 0 : 1)
                        .scaleEffect(showsOpenIcon ? 0.7 : 1)
                    toggleIcon(isHighlighted: hovering)
                        .opacity(showsOpenIcon ? 1 : 0)
                        .scaleEffect(showsOpenIcon ? 1 : 0.7)
                }
                .frame(width: 56)
                Group {
                    Text("Orbynx")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    toggleIcon(isHighlighted: hovering)
                }
                .onlyWhenOpen(isOpen)
            }
            .frame(height: 44)
            .sidebarWidth(isOpen: isOpen)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.smooth(duration: 0.2), value: hovering)
        .animation(.smooth(duration: 0.2), value: showsOpenIcon)
        .keyboardShortcut("s", modifiers: [.command, .control])
        .help(isOpen ? "Close the sidebar" : "Open the sidebar")
        .accessibilityLabel(isOpen ? "Orbynx, close the sidebar" : "Orbynx, open the sidebar")
    }

    private func toggleIcon(isHighlighted: Bool) -> some View {
        Image(systemName: "sidebar.left")
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(isHighlighted ? Theme.ink : Theme.secondaryInk)
            .frame(width: 38, height: 38)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.primary.opacity(isHighlighted ? 0.08 : 0)))
    }
}

// MARK: - Device

/// The device being shown, with its battery. Opens into the other devices.
private struct DeviceSwitcher: View {
    let device: LinkedDevice
    let others: [LinkedDevice]
    let isOpen: Bool
    @Binding var showsDevices: Bool
    var onOpenSidebar: () -> Void
    var onSelectDevice: (_ id: String) -> Void
    var onLinkNewDevice: () -> Void

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if !isOpen { onOpenSidebar() }
                withAnimation(.smooth(duration: 0.35)) { showsDevices = isOpen ? !showsDevices : true }
            } label: {
                HStack(spacing: 11) {
                    DeviceTile(device: device, showsLevel: !isOpen)
                    Group {
                        DeviceSummary(device: device)
                            .layoutPriority(1)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.secondaryInk)
                            .rotationEffect(.degrees(showsDevices ? 180 : 0))
                            .padding(.trailing, 4)
                    }
                    .onlyWhenOpen(isOpen)
                }
                .padding(7)
                .sidebarWidth(isOpen: isOpen)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isOpen ? "Show your devices" : device.name)
            .accessibilityLabel(device.name)
            .accessibilityHint("Shows your devices")

            if isOpen, showsDevices {
                VStack(alignment: .leading, spacing: 2) {
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 5)
                    ForEach(others) { other in
                        MenuRow {
                            close()
                            onSelectDevice(other.id)
                        } label: {
                            DeviceTile(device: other, size: 32)
                            DeviceSummary(device: other)
                        }
                    }
                    MenuRow {
                        close()
                        onLinkNewDevice()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 32, height: 28)
                        Text("Link New Device")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.ink)
                    }
                }
                .padding([.horizontal, .bottom], 7)
                .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.raised)
                .shadow(color: Theme.shadow(hovering || showsDevices ? 0.10 : 0.05), radius: hovering || showsDevices ? 12 : 7, y: 4)
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.edge))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.2), value: hovering)
    }

    private func close() {
        withAnimation(.smooth(duration: 0.35)) { showsDevices = false }
    }
}

/// A device's name, and its battery or why there is none.
private struct DeviceSummary: View {
    let device: LinkedDevice

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(device.name)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            HStack(spacing: 6) {
                if device.status == .connected, let battery = device.battery {
                    BatteryGlyph(battery: battery)
                    Text("\(battery.level)%")
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText(value: Double(battery.level)))
                    Text(battery.title)
                } else {
                    StatusDot(status: device.status)
                    Text(device.status.title)
                }
            }
            .font(.system(size: 11.5))
            .monospacedDigit()
            .foregroundStyle(Theme.secondaryInk)
            .lineLimit(1)
            .frame(height: 14)
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: device.battery)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MenuRow<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                label
                Spacer(minLength: 0)
            }
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Theme.palette.wash : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

// MARK: - Rows

private struct SidebarRow: View {
    let title: String
    let symbol: String
    let isOpen: Bool
    var isSelected = false
    /// The feature isn't built yet.
    var isPlanned = false
    /// Shows how many there are.
    var inbox: NotificationInbox?
    /// Shows whether it is on.
    var mirror: ScreenMirror?
    /// Shows whether there is a call.
    var line: PhoneLine?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .symbolVariant(isSelected ? .fill : .none)
                    .modifier(BellSwing(inbox: inbox))
                    .frame(width: 24)
                    .overlay(alignment: .topTrailing) {
                        // The closed sidebar has no room for the number.
                        if let inbox { UnreadDot(inbox: inbox).opacity(isOpen || isSelected ? 0 : 1).offset(x: 1, y: -2) }
                        if let mirror { LiveDot(mirror: mirror).opacity(isOpen || isSelected ? 0 : 1).offset(x: 1, y: -2) }
                        if let line { CallDot(line: line).opacity(isOpen || isSelected ? 0 : 1).offset(x: 1, y: -2) }
                    }
                    .padding(.leading, 16)
                Group {
                    Text(title)
                        .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    Spacer(minLength: 0)
                    if isPlanned {
                        Text("Soon")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(isSelected ? Theme.onAccent.opacity(0.85) : Theme.secondaryInk)
                            .padding(.trailing, 14)
                    }
                    if let mirror { LiveDot(mirror: mirror, color: isSelected ? Theme.onAccent : nil).padding(.trailing, 18) }
                    if let line { CallDot(line: line, color: isSelected ? Theme.onAccent : nil).padding(.trailing, 18) }
                    if let inbox {
                        NotificationCount(inbox: inbox, isSelected: isSelected)
                            .padding(.trailing, 14)
                    }
                }
                .onlyWhenOpen(isOpen)
            }
            .foregroundStyle(isSelected ? Theme.onAccent : Theme.ink)
            .frame(height: 40)
            .sidebarWidth(isOpen: isOpen)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                if isSelected {
                    shape.fill(Theme.accent).shadow(color: Theme.primary.opacity(Theme.isDark ? 0.36 : 0.22), radius: Theme.isDark ? 10 : 6, y: Theme.isDark ? 0 : 3)
                } else if hovering {
                    shape.fill(Theme.primary.opacity(Theme.isDark ? 0.12 : 0.07))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.smooth(duration: 0.25), value: isSelected)
        .help(isOpen ? "" : isPlanned ? "\(title), not available yet" : title)
        .accessibilityLabel(isPlanned ? "\(title), not available yet" : title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// Each looks at the notifications by itself, so that a new one draws only them
// again, not the whole sidebar.

/// The bell swings once for a new notification.
private struct BellSwing: ViewModifier {
    let inbox: NotificationInbox?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.symbolEffect(.wiggle, options: .nonRepeating, value: reduceMotion ? 0 : inbox?.alertCount ?? 0)
    }
}

/// The phone's screen is on this Mac now, also while another page is open.
private struct LiveDot: View {
    let mirror: ScreenMirror
    var color: Color?

    var body: some View {
        if mirror.isLive { StatusDot(status: .connected, color: color ?? Theme.danger).transition(.opacity) }
    }
}

/// The phone has a call now, also while another page is open.
private struct CallDot: View {
    let line: PhoneLine
    var color: Color?

    var body: some View {
        if !line.calls.isEmpty { StatusDot(status: .connected, color: color ?? Theme.success).transition(.opacity) }
    }
}

private struct UnreadDot: View {
    let inbox: NotificationInbox

    var body: some View {
        Circle().fill(Theme.accent).frame(width: 7, height: 7)
            .scaleEffect(inbox.notifications.isEmpty ? 0 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: inbox.notifications.isEmpty)
            .accessibilityHidden(true)
    }
}

private struct NotificationCount: View {
    let inbox: NotificationInbox
    let isSelected: Bool

    var body: some View {
        let count = inbox.notifications.count
        Text("\(count)")
            .font(.system(size: 11.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(isSelected ? Theme.onAccent.opacity(0.85) : Theme.secondaryInk)
            .contentTransition(.numericText(value: Double(count)))
            .opacity(count == 0 ? 0 : 1)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: count)
            .accessibilityLabel(count == 1 ? "1 notification" : "\(count) notifications")
    }
}
