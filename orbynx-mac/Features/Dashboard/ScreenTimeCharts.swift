import Charts
import OrbynxProtocol
import SwiftUI

/// The week as bars, where a click picks a day, and the hours of that day.
struct ScreenTimeCharts: View {
    let days: [ScreenTime.Day]
    let selected: ScreenTime.Day
    var onSelect: (_ date: String) -> Void

    @State private var hoveredDate: String?
    @State private var hoveredHour: Int?
    /// The bars grow from the baseline when they first appear.
    @State private var growth = 0.0

    private var average: Int { days.isEmpty ? 0 : days.reduce(0) { $0 + Int($1.seconds) } / days.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Int(selected.seconds).durationText)
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText(value: Double(selected.seconds)))
                Text("Daily average \(average.durationText)")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                Spacer(minLength: 0)
            }
            week.frame(height: 170)
            VStack(alignment: .leading, spacing: 12) {
                Text("By hour")
                    .font(Theme.title)
                    .foregroundStyle(Theme.ink)
                hours.frame(height: 104)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cardStyle(cornerRadius: 22)
        .onAppear { withAnimation(.spring(response: 0.9, dampingFraction: 0.82).delay(0.2)) { growth = 1 } }
    }

    // MARK: - Week

    private var week: some View {
        let scale = DurationScale(longest: Int(days.map(\.seconds).max() ?? 0))
        return Chart {
            ForEach(days) { day in
                let isSelected = day.date == selected.date
                BarMark(
                    x: .value("Day", day.date), y: .value("Screen time", Double(day.seconds) * growth),
                    width: .ratio(0.52)
                )
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5, style: .continuous))
                .foregroundStyle(Theme.primary.opacity(isSelected ? 1 : hoveredDate == day.date ? 0.42 : 0.24))
                .accessibilityLabel(day.title(isToday: day.date == days.last?.date))
                .accessibilityValue(Int(day.seconds).durationText)
                .annotation(position: .top, spacing: 5, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if hoveredDate == day.date { ChartTip(title: day.weekday, seconds: Int(day.seconds)) }
                }
            }
        }
        .chartXScale(domain: days.map(\.date))
        .chartYScale(domain: 0...scale.top)
        .chartXAxis {
            AxisMarks { mark in
                AxisValueLabel(centered: true) {
                    if let date = mark.as(String.self), let day = days.first(where: { $0.date == date }) {
                        Text(day.date == days.last?.date ? "Today" : day.weekday)
                            .font(.system(size: 11, weight: date == selected.date ? .semibold : .regular))
                            .foregroundStyle(date == selected.date ? Theme.ink : Theme.secondaryInk)
                    }
                }
            }
        }
        .chartYAxis { durationAxis(scale) }
        .chartOverlay { chart in
            // The whole column is the target, not only the bar.
            PlotArea(chart: chart) { point in
                hoveredDate = point.flatMap { chart.value(atX: $0, as: String.self) }
            } onClick: { point in
                if let date = chart.value(atX: point, as: String.self) { onSelect(date) }
            }
        }
        .animation(.easeOut(duration: 0.15), value: hoveredDate)
    }

    // MARK: - Hours

    private var hours: some View {
        let scale = DurationScale(longest: Int(selected.hours.max() ?? 0))
        return Chart {
            ForEach(Array(selected.hours.enumerated()), id: \.offset) { hour, seconds in
                // Not a `BarMark`: it has no width on a scale of numbers.
                RectangleMark(
                    xStart: .value("Hour", Double(hour) + 0.18), xEnd: .value("Hour", Double(hour) + 0.82),
                    yStart: .value("Screen time", 0), yEnd: .value("Screen time", Double(seconds) * growth)
                )
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous))
                .foregroundStyle(Theme.primary.opacity(hoveredHour == nil || hoveredHour == hour ? 0.85 : 0.35))
                .accessibilityLabel(Self.name(ofHour: hour))
                .accessibilityValue(Int(seconds).durationText)
                .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                    if hoveredHour == hour { ChartTip(title: Self.name(ofHour: hour), seconds: Int(seconds)) }
                }
            }
        }
        .chartXScale(domain: 0...24)
        .chartYScale(domain: 0...scale.top)
        .chartXAxis {
            AxisMarks(values: [0, 6, 12, 18]) { mark in
                AxisValueLabel(anchor: .topLeading) {
                    if let hour = mark.as(Int.self) {
                        Text(Self.name(ofHour: hour)).font(.system(size: 11)).foregroundStyle(Theme.secondaryInk)
                    }
                }
            }
        }
        .chartYAxis { durationAxis(scale) }
        .chartOverlay { chart in
            PlotArea(chart: chart) { point in
                hoveredHour = point.flatMap { chart.value(atX: $0, as: Double.self) }.map { min(23, max(0, Int($0))) }
            }
        }
        .animation(.easeOut(duration: 0.12), value: hoveredHour)
    }

    private func durationAxis(_ scale: DurationScale) -> some AxisContent {
        AxisMarks(position: .leading, values: scale.marks) { mark in
            AxisGridLine().foregroundStyle(Theme.hairline)
            AxisValueLabel {
                if let seconds = mark.as(Double.self) {
                    Text(Int(seconds).durationText)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryInk)
                        // The same width in both charts, so that they line up.
                        .frame(width: 44, alignment: .trailing)
                }
            }
        }
    }

    /// Such as "9 AM" or "09", as this Mac shows times.
    private static func name(ofHour hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_000_000))
        return date?.formatted(.dateTime.hour()) ?? "\(hour)"
    }
}

/// A vertical scale that ends on a round duration, with few marks.
nonisolated struct DurationScale: Equatable {
    /// In seconds.
    let marks: [Double]
    var top: Double { marks.last ?? 60 }

    init(longest: Int) {
        let steps = [5, 10, 15, 30, 60, 120, 180, 240, 360, 480].map { $0 * 60 }
        let step = steps.first { longest <= $0 * 3 } ?? steps[steps.count - 1]
        let count = max(1, (longest + step - 1) / step)
        marks = (0...count).map { Double($0 * step) }
    }
}

/// Follows the pointer over a chart's plot, in the plot's own coordinates.
private struct PlotArea: View {
    let chart: ChartProxy
    let onHover: (_ x: CGFloat?) -> Void
    var onClick: ((_ x: CGFloat) -> Void)? = nil

    var body: some View {
        GeometryReader { proxy in
            if let plot = chart.plotFrame.map({ proxy[$0] }) {
                Color.clear
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let point) = phase { onHover(point.x) } else { onHover(nil) }
                    }
                    .onTapGesture { onClick?($0.x) }
                    .frame(width: plot.width, height: plot.height)
                    .offset(x: plot.minX, y: plot.minY)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ChartTip: View {
    let title: String
    let seconds: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(Theme.secondaryInk)
            Text(seconds.durationText).foregroundStyle(Theme.ink).fontWeight(.semibold)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Capsule().fill(Theme.isDark ? Theme.subtleSurface : Theme.surface).shadow(color: Theme.shadow(0.14), radius: 7, y: 3))
        .overlay(Capsule().strokeBorder(Theme.hairline))
        .fixedSize()
    }
}
