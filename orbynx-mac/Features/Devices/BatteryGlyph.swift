import OrbynxProtocol
import SwiftUI

extension BatteryStatus {
    var isPluggedIn: Bool { state == .charging || state == .full || state == .notCharging }

    /// Such as "Charging".
    var title: String {
        switch state {
        case .charging: "Charging"
        case .discharging: level <= 20 ? "Low battery" : "On battery"
        case .full: "Full"
        case .notCharging: "Not charging"
        case .unspecified, .UNRECOGNIZED: "Battery"
        }
    }

    /// Such as "Charging · USB".
    var detail: String {
        let power = switch source {
        case .ac: "Power adapter"
        case .usb: "USB"
        case .wireless: "Wireless"
        case .dock: "Dock"
        case .unspecified, .UNRECOGNIZED: nil as String?
        }
        return [title, power].compactMap(\.self).joined(separator: " · ")
    }

    /// For the canvas and cards. The hero has its own colors.
    var color: Color {
        if isPluggedIn { return Theme.success }
        return level <= 10 ? Theme.danger : level <= 20 ? Theme.warning : Theme.ink
    }
}

/// A small battery that fills up to the level, with a bolt while it charges.
struct BatteryGlyph: View {
    let battery: BatteryStatus

    var body: some View {
        HStack(spacing: 1.5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .strokeBorder(battery.color.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                    .fill(battery.color)
                    .frame(width: max(2, 18 * CGFloat(battery.level) / 100))
                    .padding(2)
            }
            .frame(width: 22, height: 11)
            UnevenRoundedRectangle(bottomTrailingRadius: 1.5, topTrailingRadius: 1.5)
                .fill(battery.color.opacity(0.45))
                .frame(width: 1.5, height: 4)
            if battery.state == .charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(battery.color)
                    .symbolEffect(.pulse)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: battery)
        .accessibilityHidden(true)
    }
}
