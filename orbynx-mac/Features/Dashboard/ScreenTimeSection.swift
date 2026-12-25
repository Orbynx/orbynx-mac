import OrbynxProtocol
import SwiftUI

/// How long the device's screen was on: the week, the hours of one day and
/// the apps used on it.
struct ScreenTimeSection: View {
    let device: LinkedDevice

    /// The day the user picked. `nil` follows the phone's today.
    @State private var selectedDate: String?
    @State private var width: CGFloat = 0

    private var days: [ScreenTime.Day] { device.screenTime?.days ?? [] }
    private var selected: ScreenTime.Day? { days.first { $0.date == selectedDate } ?? days.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let selected {
                let layout = width >= 760 ? AnyLayout(HStackLayout(alignment: .top, spacing: 18)) : AnyLayout(VStackLayout(spacing: 18))
                layout {
                    ScreenTimeCharts(days: days, selected: selected) { select($0) }
                    AppUsageCard(day: selected)
                        .frame(maxWidth: width >= 760 ? 320 : .infinity)
                }
            } else {
                message
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .animation(.spring(response: 0.5, dampingFraction: 0.88), value: device.screenTime?.access)
        .onChange(of: device.id) { selectedDate = nil }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Screen time")
                .font(Theme.display(20))
                .foregroundStyle(Theme.ink)
            if device.status != .connected, !days.isEmpty {
                Text("Last known")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryInk)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(Theme.subtleSurface))
                    .overlay(Capsule().strokeBorder(Theme.hairline))
            }
            Spacer()
            if let selected, let index = days.firstIndex(of: selected) {
                StepButton(symbol: "chevron.left", label: "Previous day", isEnabled: index > 0) { select(days[index - 1].date) }
                Text(selected.title(isToday: index == days.count - 1))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.opacity)
                    .frame(minWidth: 104)
                StepButton(symbol: "chevron.right", label: "Next day", isEnabled: index < days.count - 1) { select(days[index + 1].date) }
            }
        }
        .frame(height: 30)
    }

    /// Why there are no charts.
    private var message: some View {
        HStack(spacing: 18) {
            Image(systemName: device.screenTime == nil ? "hourglass" : "lock")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.accentWash))
            VStack(alignment: .leading, spacing: 5) {
                Text(messageTitle)
                    .font(Theme.title)
                    .foregroundStyle(Theme.ink)
                Text(messageDetail)
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(3)
            }
            Spacer(minLength: 0)
        }
        .padding(22)
        .cardStyle(cornerRadius: 22)
        .accessibilityElement(children: .combine)
    }

    private var messageTitle: String {
        if device.screenTime != nil { return "\(device.name) doesn't share its screen time yet" }
        return device.status == .connected ? "Reading the screen time…" : "No screen time yet"
    }

    private var messageDetail: String {
        if device.screenTime != nil {
            return "On the phone, open Orbynx, tap this Mac and choose Allow Screen Time. Then turn on Usage access for Orbynx."
        }
        return device.status == .connected ? "This takes a moment." : "It appears once the device connects. This Mac doesn't save it."
    }

    private func select(_ date: String) {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { selectedDate = date }
    }
}

private struct StepButton: View {
    let symbol: String
    let label: String
    let isEnabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.ink)
                .frame(width: 28, height: 28)
                .background(Circle().fill(hovering && isEnabled ? Theme.subtleSurface : Theme.surface))
                .overlay(Circle().strokeBorder(Theme.hairline))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Apps

/// The most used apps of one day.
private struct AppUsageCard: View {
    let day: ScreenTime.Day
    @State private var showsAll = false

    private static let short = 6

    /// Time in apps that the phone did not list. Two apps side by side count
    /// twice in the list, so this can be too low, but never too high.
    private var others: Int { Int(max(0, day.seconds - day.apps.reduce(0) { $0 + $1.seconds })) }

    var body: some View {
        let apps = showsAll ? day.apps : Array(day.apps.prefix(Self.short))
        VStack(alignment: .leading, spacing: 16) {
            Text("Most used")
                .font(Theme.title)
                .foregroundStyle(Theme.ink)
            if day.apps.isEmpty {
                Text("No apps were used on this day.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
            }
            ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                AppRow(app: app, share: Double(app.seconds) / Double(max(1, day.apps[0].seconds)), delay: Double(index) * 0.05)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if showsAll || day.apps.count <= Self.short, others >= 60 {
                HStack {
                    Text("Other apps")
                    Spacer()
                    Text(others.durationText).monospacedDigit()
                }
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryInk)
            }
            if day.apps.count > Self.short {
                Button(showsAll ? "Show Less" : "Show All \(day.apps.count) Apps") {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { showsAll.toggle() }
                }
                .buttonStyle(SecondaryButtonStyle(height: 28))
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cardStyle(cornerRadius: 22)
    }
}

private struct AppRow: View {
    let app: ScreenTime.App
    /// Of the most used app's time, 0 to 1.
    let share: Double
    let delay: Double
    @State private var grown = false

    var body: some View {
        HStack(spacing: 12) {
            Text(app.name.prefix(1).uppercased())
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accentWash))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(app.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(Int(app.seconds).durationText)
                        .font(Theme.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryInk)
                        .contentTransition(.numericText())
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.hairline)
                        Capsule().fill(Theme.accent).frame(width: max(4, proxy.size.width * (grown ? share : 0)))
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
        }
        .help(app.id)
        .accessibilityElement(children: .combine)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.85).delay(0.15 + delay)) { grown = true } }
    }
}

// MARK: - Text

extension Int {
    /// Seconds as "3h 42m", "42m" or "<1m".
    var durationText: String {
        let minutes = self / 60
        if minutes == 0 { return self > 0 ? "<1m" : "0m" }
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

extension ScreenTime.Day {
    /// Such as "Today" or "Mon, Dec 21".
    func title(isToday: Bool) -> String {
        if isToday { return "Today" }
        return day?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) ?? date
    }

    /// Such as "Mon".
    var weekday: String { day?.formatted(.dateTime.weekday(.abbreviated)) ?? date }
}
