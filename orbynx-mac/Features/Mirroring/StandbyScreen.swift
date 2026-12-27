import SwiftUI

/// What the drawn phone shows while the real one doesn't: a lock screen in the
/// colors of the theme. White text is easy to read on it in every palette.
struct StandbyScreen<Content: View>: View {
    let metrics: PhoneMetrics
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            wallpaper
            content
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .padding(.vertical, metrics.screen.height * 0.07)
                .frame(width: metrics.screen.width, height: metrics.screen.height)
        }
        .environment(\.colorScheme, .dark)
    }

    private var wallpaper: some View {
        let palette = Theme.palette
        let deep = palette.secondary.mix(with: .black, by: palette.isDark ? 0.80 : 0.55)
        let size = max(metrics.screen.width, metrics.screen.height)
        return ZStack {
            deep
            RadialGradient(colors: [palette.primary.mix(with: .black, by: 0.30).opacity(0.95), .clear], center: .init(x: 0.12, y: 0.02), startRadius: 0, endRadius: size * 0.62)
            RadialGradient(colors: [palette.highlight.mix(with: .black, by: 0.45).opacity(0.75), .clear], center: .init(x: 1.05, y: 0.92), startRadius: 0, endRadius: size * 0.55)
            // Light on the glass.
            LinearGradient(stops: [
                .init(color: .white.opacity(0.10), location: 0), .init(color: .white.opacity(0.02), location: 0.32), .init(color: .clear, location: 0.33),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .accessibilityHidden(true)
    }
}

/// The time, as on a locked phone, and the way to start.
struct StandbyClock<Action: View>: View {
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 2) {
            TimelineView(.everyMinute) { timeline in
                VStack(spacing: 2) {
                    Text(timeline.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.system(size: 14, weight: .medium))
                        .opacity(0.85)
                    Text(timeline.date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
                        .font(.system(size: 68, weight: .thin).monospacedDigit())
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 12)
            action
            Text("Your phone asks you first")
                .font(.system(size: 11.5, weight: .medium))
                .opacity(0.7)
                .padding(.top, 12)
        }
    }
}

/// Says what goes on, or why there is no screen.
struct StandbyMessage<Action: View>: View {
    let symbol: String
    let title: String
    let detail: String
    var isWaiting = false
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .frame(width: 72, height: 72)
                .background(Circle().fill(.white.opacity(0.12)))
                .overlay(Circle().strokeBorder(.white.opacity(0.20)))
                .background { if isWaiting { WaitingRings() } }
                .padding(.bottom, 14)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 18, weight: .semibold))
            Text(detail)
                .font(.system(size: 12.5))
                .lineSpacing(3)
                .opacity(0.82)
                .frame(maxWidth: 260)
            action.padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }
}

/// Spreads from the symbol while the phone's user is asked. Drawn from the time:
/// an endless animation would also move the rings while the page appears.
private struct WaitingRings: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let seconds = 2.7

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate / Self.seconds
            ZStack {
                ForEach(0..<3) { index in
                    let progress = reduceMotion ? 0 : (time + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                    Circle()
                        .stroke(.white.opacity(0.45 * (1 - progress)), lineWidth: 1)
                        .scaleEffect(1 + 1.3 * (1 - pow(1 - progress, 2)))
                }
            }
        }
    }
}

/// For buttons on the standby screen.
struct GlassButtonStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View { GlassButton(configuration: configuration, isProminent: isProminent) }

    private struct GlassButton: View {
        let configuration: Configuration
        let isProminent: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13.5, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(isProminent ? Color(hex: 0x14161B) : .white)
                .padding(.horizontal, 20)
                .frame(height: 42)
                .background(Capsule().fill(.white.opacity(isProminent ? (hovering ? 1 : 0.92) : (hovering ? 0.24 : 0.15))))
                .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.8))
                .shadow(color: .black.opacity(isProminent ? 0.30 : 0), radius: 12, y: 6)
                .opacity(isEnabled ? 1 : 0.5)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}
