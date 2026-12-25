import Foundation
import Observation
import OrbynxProtocol

/// The notifications of one phone, and what this Mac's user does with them.
///
/// Private to the phone's user: everything stays in memory, is never logged,
/// and is forgotten with the device. After the phone leaves, the list stays as
/// it was, until the phone sends a new one.
@Observable
final class NotificationInbox {
    /// Something that was cleared here, and not on the phone yet.
    struct Undo: Equatable, Identifiable {
        let id = UUID()
        fileprivate(set) var ids: Set<String>
    }

    /// What happens to one notification on this Mac.
    enum Activity: Equatable {
        /// The phone was asked to press this action.
        case pressing(action: Int32)
        case failed(NotificationActionError)
    }

    /// What someone who doesn't look at the page should know.
    enum News: Equatable {
        /// The whole list is here for the first time.
        case opened
        /// New or changed, and the phone draws attention to them. More than one
        /// if they came while the phone was away.
        case arrived([PhoneNotification])
        /// Cleared, here or on the phone.
        case gone([String])
    }

    /// Whether the phone's user lets Orbynx read them. `nil` until the phone
    /// says so. One with an older Orbynx never does.
    private(set) var access: Bool?
    private(set) var isConnected = false
    /// Newest first, without what was cleared here.
    private(set) var notifications: [PhoneNotification] = []
    private(set) var activities: [String: Activity] = [:]
    private(set) var undo: Undo?
    /// Those that came while the user could watch, until they were shown.
    private(set) var arrivals: Set<String> = []
    /// How many came that the phone draws attention to, since Orbynx was opened.
    private(set) var alertCount = 0
    /// By the ids that the notifications use. `nil` for one that can't be shown.
    private(set) var pictures: [String: NotificationPicture?] = [:]
    /// Replies that were not sent, by notification.
    var drafts: [String: String] = [:]
    @ObservationIgnored var onNews: (News) -> Void = { _ in }

    /// All that the phone has, by id.
    @ObservationIgnored private var all: [String: PhoneNotification] = [:]
    /// Cleared here. The phone may not know yet.
    @ObservationIgnored private var hidden: Set<String> = []
    /// Announced by the last sync, and not here yet. They are not new.
    @ObservationIgnored private var expected: Set<String> = []
    /// The whole list was here once, so what differs from it is news.
    @ObservationIgnored private var isOpened = false
    /// News since the last sync, until all that it announced is here.
    @ObservationIgnored private var missed: [String] = []
    @ObservationIgnored private var session: DeviceSession?
    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var loaders = 0
    @ObservationIgnored private var undoTimer: Task<Void, Never>?
    @ObservationIgnored private let undoTime: Duration

    private static let maxLoaders = 4

    init(undoTime: Duration = .seconds(4)) {
        self.undoTime = undoTime
    }

    func picture(_ id: String?) -> NotificationPicture? { id.flatMap { pictures[$0] ?? nil } }

    // MARK: - From the phone

    func connected(_ session: DeviceSession) {
        self.session = session
        isConnected = true
    }

    /// Does nothing if a newer session took over already.
    func disconnected(_ session: DeviceSession) {
        guard self.session === session else { return }
        self.session = nil
        isConnected = false
    }

    func sync(_ sync: NotificationSync) {
        access = sync.access
        let ids = Set(sync.ids)
        expected = ids
        // What the phone still has was not cleared, unless it doesn't know yet.
        hidden = undo?.ids ?? []
        remove(all.keys.filter { !ids.contains($0) })
        if !sync.access { (isOpened, missed) = (false, []) }
        finishSync()
    }

    func post(_ notification: PhoneNotification) {
        guard access == true else { return }
        let id = notification.id
        let isExpected = expected.remove(id) != nil
        defer { if isExpected { finishSync() } }
        guard all[id] != notification else { return }
        let isChanged = all[id]?.revision != notification.revision
        if !isExpected, all[id] == nil || notification.alerts && isChanged {
            arrivals.insert(id)
            if notification.alerts { alertCount += 1 }
        }
        all[id] = notification
        if isChanged {
            if case .failed = activities[id] { activities[id] = nil }
            // The user hasn't seen this one, so it must not go with the others.
            hidden.remove(id)
            undo?.ids.remove(id)
        }
        // The phone does the same. This only keeps a broken one from filling the memory.
        if all.count > PhoneNotification.maxNotifications, let oldest = all.values.min(by: { Self.isNewer($1, $0) }) { remove([oldest.id]) }
        show()
        loadPictures()
        // Not what the phone's user wrote, which is the end of the chat after a reply.
        guard isChanged, notification.alerts, notification.messages.last?.mine != true else { return }
        if isExpected { missed.append(id) } else { onNews(.arrived([notification])) }
    }

    func remove(_ ids: [String]) {
        for id in ids {
            all[id] = nil
            hidden.remove(id)
            expected.remove(id)
            arrivals.remove(id)
            activities[id] = nil
            drafts[id] = nil
            undo?.ids.remove(id)
        }
        let used = Set(all.values.flatMap { [$0.app.iconOrNil, $0.avatarOrNil] }.compactMap(\.self))
        let unused = pictures.keys.filter { !used.contains($0) }
        if !unused.isEmpty { unused.forEach { pictures.removeValue(forKey: $0) } }
        show()
    }

    /// The device was removed.
    func forget() {
        undoTimer?.cancel()
        remove(Array(all.keys))
        (undo, access, expected, pictures) = (nil, nil, [], [:])
        (isOpened, missed) = (false, [])
    }

    // MARK: - From the user

    /// It was shown, so it doesn't arrive again.
    func hasArrived(_ id: String) {
        arrivals.remove(id)
    }

    /// Clears them here at once, and on the phone too. More than one can be
    /// taken back for a moment, so the phone is told only after that.
    func clear(_ ids: [String]) {
        let ids = Set(ids.filter { all[$0]?.clearable == true && !hidden.contains($0) })
        guard !ids.isEmpty else { return }
        for id in ids { activities[id] = nil }
        guard isConnected else {
            for id in ids { activities[id] = .failed(.offline) }
            return
        }
        hidden.formUnion(ids)
        show()
        guard ids.count > 1 else {
            Task { await send(clearing: ids) }
            return
        }
        finishUndo()
        undo = Undo(ids: ids)
        undoTimer = Task { [weak self, undoTime] in
            try? await Task.sleep(for: undoTime)
            if !Task.isCancelled { self?.finishUndo() }
        }
    }

    func undoClear() {
        undoTimer?.cancel()
        guard let ids = undo?.ids else { return }
        undo = nil
        hidden.subtract(ids)
        show()
    }

    /// Presses a button.
    func press(_ action: PhoneNotification.Action, of notification: PhoneNotification) async {
        await perform(action, of: notification, text: nil)
    }

    /// Returns whether the app on the phone has it. If not, the text stays in `drafts`.
    @discardableResult
    func reply(_ text: String, with action: PhoneNotification.Action, to notification: PhoneNotification) async -> Bool {
        let text = String(String.UnicodeScalarView(text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(PhoneNotification.maxText)))
        guard !text.isEmpty else { return false }
        drafts[notification.id] = text
        let isSent = await perform(action, of: notification, text: text)
        if isSent, drafts[notification.id] == text { drafts[notification.id] = nil }
        return isSent
    }

    /// Hides it here and on the phone, which brings it back later.
    func snooze(_ notification: PhoneNotification, minutes: Int) async {
        let id = notification.id
        guard all[id] != nil, let session else { return fail([id], .offline) }
        hidden.insert(id)
        activities[id] = nil
        show()
        do {
            try await session.perform { .snoozeNotification(.init(request: $0, id: id, minutes: minutes)) }
            await showIfItStays([id])
        } catch {
            fail([id], error)
        }
    }

    // MARK: - Private

    @discardableResult
    private func perform(_ action: PhoneNotification.Action, of notification: PhoneNotification, text: String?) async -> Bool {
        let id = notification.id
        if case .pressing = activities[id] { return false }
        guard all[id] != nil, let session else {
            fail([id], .offline)
            return false
        }
        activities[id] = .pressing(action: action.id)
        do {
            try await session.perform {
                .pressNotification(.init(request: $0, id: id, revision: notification.revision, action: action.id, text: text))
            }
            if case .pressing = activities[id] { activities[id] = nil }
            return true
        } catch {
            fail([id], error)
            return false
        }
    }

    /// All that the last sync announced is here.
    private func finishSync() {
        guard access == true, expected.isEmpty else { return }
        let news = missed.compactMap { id in notifications.first { $0.id == id } }
        missed = []
        if !isOpened {
            isOpened = true
            onNews(.opened)
        } else if !news.isEmpty {
            onNews(.arrived(news))
        }
    }

    private func finishUndo() {
        undoTimer?.cancel()
        guard let ids = undo?.ids else { return }
        undo = nil
        if !ids.isEmpty { Task { await send(clearing: ids) } }
    }

    private func send(clearing ids: Set<String>) async {
        guard let session else { return fail(ids, .offline) }
        do {
            try await session.perform { .dismissNotifications(.init(request: $0, ids: ids.sorted())) }
            await showIfItStays(ids)
        } catch .gone {
            await showIfItStays(ids)
        } catch {
            fail(ids, error)
        }
    }

    /// The phone did it, so it also says that they are gone. If it doesn't, the
    /// app or the system kept them, and hiding them would be wrong.
    private func showIfItStays(_ ids: Set<String>) async {
        try? await Task.sleep(for: .seconds(3))
        guard isConnected else { return }
        hidden.subtract(ids)
        show()
    }

    private func fail(_ ids: Set<String>, _ error: NotificationActionError) {
        for id in ids where all[id] != nil { activities[id] = .failed(error) }
        hidden.subtract(ids)
        show()
    }

    private func show() {
        let visible = all.values.filter { !hidden.contains($0.id) }.sorted(by: Self.isNewer)
        guard visible != notifications else { return }
        let gone = Set(notifications.map(\.id)).subtracting(visible.map(\.id))
        notifications = visible
        if !gone.isEmpty { onNews(.gone(gone.sorted())) }
    }

    private static func isNewer(_ first: PhoneNotification, _ second: PhoneNotification) -> Bool {
        (first.time, first.id) > (second.time, second.id)
    }

    /// A few at a time, so that commands don't wait behind them.
    private func loadPictures() {
        while loaders < Self.maxLoaders, let id = nextPicture() {
            loaders += 1
            Task {
                var next: String? = id
                while let id = next {
                    await load(id)
                    next = nextPicture()
                }
                loaders -= 1
            }
        }
    }

    private func nextPicture() -> String? {
        guard session != nil else { return nil }
        for notification in notifications {
            for case let id? in [notification.app.iconOrNil, notification.avatarOrNil] where pictures[id] == nil && !loading.contains(id) {
                loading.insert(id)
                return id
            }
        }
        return nil
    }

    private func load(_ id: String) async {
        defer { loading.remove(id) }
        guard let session, let png = try? await session.picture(id) else { return }
        let picture = await Task.detached { png.data.flatMap(NotificationPicture.init) }.value
        // Not if the notification went away meanwhile.
        if all.values.contains(where: { $0.app.iconOrNil == id || $0.avatarOrNil == id }) { pictures.updateValue(picture, forKey: id) }
    }
}
