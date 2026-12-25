import OrbynxProtocol
import SwiftUI

/// The battery as the core of the Orbynx mark: a ring that fills up to the
/// level, with satellites that circle it while the device is connected. For
/// the dark hero.
struct BatteryOrbit: View {
    let battery: BatteryStatus?
    let isConnected: Bool
    private let size: CGFloat = 156

    @State private var shownLevel = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Orbit: Identifiable {
        let id: Int
        let width, height: CGFloat
        let tilt, speed: Double
        let dot: CGFloat
    }

    private let orbits = [
        Orbit(id: 0, width: 1.62, height: 0.92, tilt: -22, speed: 0.42, dot: 9),
        Orbit(id: 1, width: 1.44, height: 1.12, tilt: 30, speed: -0.30, dot: 6),
    ]

    var body: some View {
        ZStack {
            TimelineView(.animation(paused: !isConnected || reduceMotion)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(orbits) { orbit in
                        ZStack {
                            Ellipse().stroke(.white.opacity(0.16), lineWidth: 1)
                            satellite(orbit, time: time)
                        }
                        .frame(width: size * orbit.width, height: size * orbit.height)
                        .rotationEffect(.degrees(orbit.tilt))
                    }
                }
            }
            .opacity(isConnected ? 1 : 0.5)

            Circle().fill(.black.opacity(0.16))
            Circle().strokeBorder(.white.opacity(0.16), lineWidth: 9)
            Circle()
                .inset(by: 4.5)
                .trim(from: 0, to: CGFloat(shownLevel) / 100)
                .stroke(.white, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: .white.opacity(0.35), radius: 6)
                .opacity(shownLevel == 0 ? 0 : isConnected ? 1 : 0.5)
            label
        }
        .frame(width: size, height: size)
        .onAppear { show(battery) }
        .onChange(of: battery) { _, battery in show(battery) }
        .accessibilityElement()
        .accessibilityLabel("Battery")
        .accessibilityValue(battery.map { "\($0.level) percent, \($0.detail)\(isConnected ? "" : ", last known")" } ?? "Not known yet")
    }

    private var label: some View {
        VStack(spacing: 3) {
            if let battery {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(shownLevel)")
                        .font(.system(size: 42, weight: .semibold, design: .rounded))
                        .contentTransition(.numericText(value: Double(shownLevel)))
                    Text("%")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .opacity(0.8)
                }
                HStack(spacing: 4) {
                    if !isConnected {
                        // The icons say what it does now.
                    } else if battery.state == .charging {
                        Image(systemName: "bolt.fill").symbolEffect(.pulse)
                    } else if battery.state == .discharging, battery.level <= 20 {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    Text(isConnected ? battery.title : "Last known")
                }
                .font(.system(size: 11, weight: .semibold))
                .opacity(0.9)
            } else {
                Image(systemName: "battery.0percent")
                    .font(.system(size: 26, weight: .medium))
                Text(isConnected ? "Reading…" : "Not known yet")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.9)
            }
        }
        .foregroundStyle(.white)
    }

    private func satellite(_ orbit: Orbit, time: Double) -> some View {
        let angle = time * orbit.speed + Double(orbit.id) * 2.4 + 0.7
        return Circle()
            .fill(Theme.highlight)
            .frame(width: orbit.dot, height: orbit.dot)
            .shadow(color: Theme.highlight.opacity(0.7), radius: 5)
            .offset(x: size * orbit.width / 2 * cos(angle), y: size * orbit.height / 2 * sin(angle))
    }

    private func show(_ battery: BatteryStatus?) {
        withAnimation(.spring(response: 1.1, dampingFraction: 0.85).delay(shownLevel == 0 ? 0.25 : 0)) { shownLevel = Int(battery?.level ?? 0) }
    }
}
