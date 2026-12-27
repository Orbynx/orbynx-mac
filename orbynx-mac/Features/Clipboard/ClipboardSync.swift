import Foundation
import Observation
import OrbynxProtocol

/// Puts the text that is copied on a phone on this Mac's clipboard. It needs no window.
///
/// - Texts stay in memory, are never logged, and are forgotten with the device.
/// - After a connection was lost, the phone sends its last text again. It must
///   not replace what the user copied on this Mac meanwhile.
@Observable
final class ClipboardSync {
    /// The last text of a phone.
    struct Item: Equatable {
        let id: Int64
        /// Empty if it is too long.
        let text: String
        let isTooLong: Bool
        let copiedAt: Date
        /// Whether this Mac's clipboard got it.
        var isPlaced: Bool
    }

    /// By device id.
    private var items: [String: Item] = [:]
    /// The devices for which the user turned it off. Saved.
    private var turnedOff: Set<String>

    /// What this last put on the clipboard, and its count after that.
    @ObservationIgnored private var placed: (text: String, count: Int)?
    /// The count of the clipboard when each device left.
    @ObservationIgnored private var countsAtEnd: [String: Int] = [:]

    @ObservationIgnored private let pasteboard: any Pasteboard
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date

    private static let key = "orbynx.clipboard-off"
    /// A phone needs some time to connect again. What was copied in that time is still what the user wants to paste.
    static let recent: Int64 = 60

    init(pasteboard: any Pasteboard = SystemPasteboard(), defaults: UserDefaults = .standard, now: @escaping () -> Date = { .now }) {
        (self.pasteboard, self.defaults, self.now) = (pasteboard, defaults, now)
        turnedOff = Set(defaults.stringArray(forKey: Self.key) ?? [])
    }

    func isOn(_ deviceId: String) -> Bool { !turnedOff.contains(deviceId) }

    /// The phone must be told: it sends its texts only to a Mac that subscribed to them.
    func turn(_ on: Bool, for deviceId: String) {
        if on { turnedOff.remove(deviceId) } else { turnedOff.insert(deviceId) }
        defaults.set(turnedOff.sorted(), forKey: Self.key)
    }

    func last(from deviceId: String) -> Item? { items[deviceId] }

    /// - Parameter text: valid.
    func received(_ text: ClipboardText, from deviceId: String) {
        // One that was on its way when the user turned it off, or that is here already.
        guard isOn(deviceId), items[deviceId]?.id != text.id else { return }
        // Nothing else was copied here since it left, or this is certainly newer.
        let isWanted = text.seconds <= Self.recent || countsAtEnd[deviceId] == pasteboard.changeCount
        items[deviceId] = Item(
            id: text.id, text: text.text, isTooLong: text.tooLong,
            // The phone can say any number.
            copiedAt: now().addingTimeInterval(-TimeInterval(text.seconds)), isPlaced: isWanted && !text.tooLong
        )
        if isWanted, !text.tooLong { put(text.text) }
    }

    /// The user wants the last text of a device after all.
    func place(from deviceId: String) {
        guard let item = items[deviceId], !item.isTooLong else { return }
        items[deviceId]?.isPlaced = true
        put(item.text)
    }

    /// The connection to a device ended.
    func disconnected(_ deviceId: String) {
        countsAtEnd[deviceId] = pasteboard.changeCount
    }

    /// Forgets what belongs to devices that were removed.
    func keep(only ids: [String]) {
        items = items.filter { ids.contains($0.key) }
        countsAtEnd = countsAtEnd.filter { ids.contains($0.key) }
        guard !turnedOff.isSubset(of: ids) else { return }
        turnedOff.formIntersection(ids)
        defaults.set(turnedOff.sorted(), forKey: Self.key)
    }

    /// Some apps copy the same text twice. If it is still there, putting it there again would only fill the history of clipboard apps.
    private func put(_ text: String) {
        if let placed, placed.text == text, placed.count == pasteboard.changeCount { return }
        pasteboard.put(text)
        placed = (text, pasteboard.changeCount)
    }
}
