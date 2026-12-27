import Foundation
import Observation
import OrbynxProtocol

/// Puts the text that is copied on a phone on this Mac's clipboard, and keeps the last ones. It needs no window.
///
/// - Texts stay in memory, are never logged, and are forgotten with the device.
/// - After a connection was lost, the phone sends its last text again. It must
///   not replace what the user copied on this Mac meanwhile.
@Observable
final class ClipboardSync {
    /// A text that was copied on a phone.
    struct Item: Identifiable, Equatable {
        let id: Int64
        /// Empty if it is too long.
        let text: String
        let isTooLong: Bool
        let copiedAt: Date
        /// Whether this Mac's clipboard got it.
        var isPlaced: Bool

        /// How it starts, in one line. Enough to recognize it: laying out all of it would be slow.
        var summary: String {
            text.drop(while: \.isWhitespace).prefix(Self.summaryLength).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }

        private static let summaryLength = 300
    }

    /// How many texts of each phone are kept. Few enough to find one at a glance,
    /// and at most 1.3 MB, because a text has at most 65 KB.
    static let limit = 20

    /// By device id, the newest first. Each text is there once.
    private var items: [String: [Item]] = [:]
    /// The last copy that each phone sent, also if the user removed it: the phone sends it again after each lost connection.
    @ObservationIgnored private var lastIds: [String: Int64] = [:]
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

    /// The last texts of a device, the newest first.
    func history(of deviceId: String) -> [Item] { items[deviceId] ?? [] }

    /// - Parameter text: valid.
    func received(_ text: ClipboardText, from deviceId: String) {
        // One that was on its way when the user turned it off, or that is here already.
        guard isOn(deviceId), lastIds[deviceId] != text.id else { return }
        lastIds[deviceId] = text.id
        // Nothing else was copied here since it left, or this is certainly newer.
        let isWanted = text.seconds <= Self.recent || countsAtEnd[deviceId] == pasteboard.changeCount
        add(Item(
            id: text.id, text: text.text, isTooLong: text.tooLong,
            // The phone can say any number.
            copiedAt: now().addingTimeInterval(-TimeInterval(text.seconds)), isPlaced: isWanted && !text.tooLong
        ), to: deviceId)
        if isWanted, !text.tooLong { put(text.text) }
    }

    /// The user wants a text of the history on this Mac's clipboard. It keeps its place there.
    func place(_ id: Item.ID, of deviceId: String) {
        guard let index = items[deviceId]?.firstIndex(where: { $0.id == id }), let item = items[deviceId]?[index], !item.isTooLong else { return }
        items[deviceId]?[index].isPlaced = true
        put(item.text)
    }

    /// Takes a text out of the history. This Mac's clipboard stays as it is.
    func remove(_ id: Item.ID, of deviceId: String) {
        items[deviceId]?.removeAll { $0.id == id }
    }

    func clear(_ deviceId: String) {
        items[deviceId] = nil
    }

    private func add(_ item: Item, to deviceId: String) {
        var history = history(of: deviceId)
        // A text that is copied again moves to the top. One that was too long only says why it isn't here, until the next one.
        history.removeAll { $0.id == item.id || $0.isTooLong || (!item.isTooLong && $0.text == item.text) }
        history.insert(item, at: 0)
        items[deviceId] = Array(history.prefix(Self.limit))
    }

    /// The connection to a device ended.
    func disconnected(_ deviceId: String) {
        countsAtEnd[deviceId] = pasteboard.changeCount
    }

    /// Forgets what belongs to devices that were removed.
    func keep(only ids: [String]) {
        items = items.filter { ids.contains($0.key) }
        lastIds = lastIds.filter { ids.contains($0.key) }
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
