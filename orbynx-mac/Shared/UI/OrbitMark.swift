import SwiftUI

/// The Orbynx mark: a gradient core with satellites on tilted orbits.
/// Satellites pass in front of and behind the core.
struct OrbitMark: View {
    var size: CGFloat
    /// Whether the satellites move.
    var animated = true
    /// How much of each orbit line is drawn (0–1), for the launch animation.
    var orbitProgress: CGFloat = 1
    /// Scale of the core (the launch animation grows it in).
    var coreScale: CGFloat = 1
    /// Colors to draw with. `nil` follows the selected theme.
    var palette: ThemePalette? = nil

    private var colors: ThemePalette { palette ?? Theme.palette }

    private struct Orbit: Identifiable {
        let id: Int
        let width: CGFloat
        let height: CGFloat
        let tilt: Double
        let speed: Double
        let phase: Double
        let color: Color
        let dot: CGFloat
    }

    private var orbits: [Orbit] {
        [
            Orbit(id: 0, width: 1.00, height: 0.40, tilt: -24, speed: 0.95, phase: 0.4, color: colors.primary, dot: 0.080),
            Orbit(id: 1, width: 0.84, height: 0.30, tilt: 34, speed: -0.70, phase: 2.6, color: colors.highlight, dot: 0.062),
            Orbit(id: 2, width: 0.66, height: 0.66, tilt: 0, speed: 0.55, phase: 4.4, color: colors.secondary, dot: 0.046),
        ]
    }

    var body: some View {
        let orbits = orbits
        return TimelineView(.animation(paused: !animated)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(orbits) { orbit in
                    Ellipse()
                        .trim(from: 0, to: orbitProgress)
                        .stroke(
                            LinearGradient(
                                colors: [orbit.color.opacity(colors.isDark ? 0.7 : 0.42), orbit.color.opacity(0.08)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: max(1, size * 0.011)
                        )
                        .frame(width: size * orbit.width, height: size * orbit.height)
                        .rotationEffect(.degrees(orbit.tilt))
                        .zIndex(0)
                }

                core.zIndex(1)

                ForEach(orbits) { orbit in
                    satellite(orbit, time: time)
                }
            }
            .frame(width: size, height: size)
        }
        .accessibilityHidden(true)
    }

    private var core: some View {
        let diameter = size * 0.34
        return Circle()
            .fill(colors.gradient)
            .overlay(
                Circle().fill(
                    RadialGradient(
                        colors: [.white.opacity(0.55), .clear],
                        center: UnitPoint(x: 0.32, y: 0.26),
                        startRadius: 0,
                        endRadius: diameter * 0.55
                    )
                )
            )
            .frame(width: diameter, height: diameter)
            // A shadow below it, or its own light all around.
            .shadow(color: colors.primary.opacity(colors.isDark ? 0.6 : 0.35), radius: size * (colors.isDark ? 0.13 : 0.09), y: colors.isDark ? 0 : size * 0.03)
            .scaleEffect(coreScale)
    }

    @ViewBuilder
    private func satellite(_ orbit: Orbit, time: Double) -> some View {
        let angle = time * orbit.speed + orbit.phase
        let a = size * orbit.width / 2
        let b = size * orbit.height / 2
        let tilt = orbit.tilt * .pi / 180
        let px = a * cos(angle)
        let py = b * sin(angle)
        let x = px * cos(tilt) - py * sin(tilt)
        let y = px * sin(tilt) + py * cos(tilt)
        // Lower half of the (untilted) ellipse is nearer the viewer.
        let depth = (sin(angle) + 1) / 2
        let diameter = size * orbit.dot * (0.8 + 0.35 * depth)

        Circle()
            .fill(orbit.color)
            .overlay(Circle().fill(RadialGradient(colors: [.white.opacity(0.7), .clear], center: .topLeading, startRadius: 0, endRadius: diameter)))
            .frame(width: diameter, height: diameter)
            .shadow(color: orbit.color.opacity(colors.isDark ? 0.9 : 0.5), radius: diameter * (colors.isDark ? 0.8 : 0.5))
            .opacity(orbitProgress < 1 ? Double(orbitProgress) : 0.55 + 0.45 * depth)
            .offset(x: x, y: y)
            .zIndex(sin(angle) > 0 ? 2 : 0.5)
    }
}

#Preview {
    OrbitMark(size: 180)
        .padding(60)
        .background(.white)
}
