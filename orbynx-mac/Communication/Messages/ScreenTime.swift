import Foundation
import OrbynxProtocol

nonisolated extension ScreenTime {
    /// These limits are a shared contract with Android.
    static let maxDays = 7
    static let maxApps = 12
    static let maxNameLength = 40

    /// Whether every value follows the contract. The phone is trusted, but its
    /// messages are still input from the network.
    var isValid: Bool {
        days.count <= Self.maxDays
            && Set(days.map(\.date)).count == days.count
            && days.allSatisfy(\.isValid)
    }
}

nonisolated extension ScreenTime.Day: @retroactive Identifiable {
    public var id: String { date }
}

nonisolated extension ScreenTime.App: @retroactive Identifiable {}

nonisolated extension ScreenTime.Day {
    /// Noon on `date` in this Mac's calendar, only to show the day's name.
    var day: Date? {
        let parts = date.split(separator: "-", omittingEmptySubsequences: false)
        guard date.count == 10, parts.map(\.count) == [4, 2, 2],
              date.utf8.allSatisfy({ $0 == UInt8(ascii: "-") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        let components = DateComponents(calendar: Calendar(identifier: .gregorian), year: year, month: month, day: day, hour: 12)
        return components.isValidDate ? components.date : nil
    }

    fileprivate var isValid: Bool {
        // Up to 25 hours when the clocks change, and one hour can come twice.
        let limit: Int32 = 25 * 3600
        return day != nil
            && (0...limit).contains(seconds)
            && hours.count == 24 && hours.allSatisfy { (0...7200).contains($0) }
            && apps.count <= ScreenTime.maxApps
            && Set(apps.map(\.id)).count == apps.count
            && apps.allSatisfy { app in
                (0...limit).contains(app.seconds)
                    && (1...255).contains(app.id.utf8.count)
                    && !app.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && app.name.count <= ScreenTime.maxNameLength
                    && app.name.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
            }
    }
}
