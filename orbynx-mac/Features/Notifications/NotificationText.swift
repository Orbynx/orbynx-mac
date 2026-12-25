import Foundation
import OrbynxProtocol

/// The words of the Notifications page.
nonisolated enum NotificationText {
    /// How long ago, such as `2 min`.
    static func age(of time: Int64, now: Date) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(time))
        let seconds = now.timeIntervalSince(date)
        // The phone's clock can be a little ahead.
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h" }
        if seconds < 7 * 86_400 { return date.formatted(.dateTime.weekday(.abbreviated).hour().minute()) }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    static func subtitle(count: Int, shown: Int, deviceName: String, isConnected: Bool) -> String {
        let number = shown < count ? "\(shown) of \(count)" : count == 0 ? "None" : "\(count)"
        return "\(number) on \(deviceName)" + (isConnected ? "" : ", last known")
    }

    static func cleared(_ count: Int) -> String {
        count == 1 ? "1 notification cleared" : "\(count) notifications cleared"
    }

    /// What VoiceOver reads for a card.
    static func summary(of notification: PhoneNotification, now: Date) -> String {
        let text = notification.messages.last?.text ?? notification.text
        return [notification.app.name, notification.title, text, age(of: notification.time, now: now)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static let snoozeTimes: [(title: String, minutes: Int)] = [
        ("15 Minutes", 15), ("1 Hour", 60), ("3 Hours", 180), ("Until This Time Tomorrow", 1_440),
    ]
}
