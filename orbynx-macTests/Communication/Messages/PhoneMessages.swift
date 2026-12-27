import Foundation
import OrbynxProtocol
@testable import orbynx_mac

// Shorter initializers for what only a phone sends, so only tests make it.

nonisolated extension PairRequest {
    init(sessionId: UUID, device: DeviceDescription) {
        self.init()
        (sessionID, self.device) = (sessionId.uuidString.lowercased(), device)
    }
}

nonisolated extension BatteryStatus {
    init(level: Int32, state: State, source: Source = .unspecified) {
        self.init()
        (self.level, self.state, self.source) = (level, state, source)
    }
}

nonisolated extension ScreenTime {
    init(access: Bool, days: [Day]) {
        self.init()
        (self.access, self.days) = (access, days)
    }
}

nonisolated extension ScreenTime.Day {
    init(date: String, seconds: Int32, hours: [Int32], apps: [ScreenTime.App]) {
        self.init()
        (self.date, self.seconds, self.hours, self.apps) = (date, seconds, hours, apps)
    }
}

nonisolated extension ScreenTime.App {
    init(id: String, name: String, seconds: Int32) {
        self.init()
        (self.id, self.name, self.seconds) = (id, name, seconds)
    }
}

nonisolated extension FileList {
    init(id: Int32, page: Page<FileEntry>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension FileListFailure {
    init(id: Int32, reason: Reason) {
        self.init()
        (self.id, self.reason) = (id, reason)
    }
}

nonisolated extension FileStart {
    init(id: Int32, size: Int64, modified: Int64) {
        self.init()
        (self.id, self.size, self.modified) = (id, size, modified)
    }
}

nonisolated extension FileData {
    init(id: Int32, content: Data) {
        self.init()
        (self.id, self.content) = (id, content)
    }
}

nonisolated extension FileEnd {
    init(id: Int32) {
        self.init()
        self.id = id
    }
}

nonisolated extension FileDownloadFailure {
    init(id: Int32, reason: Reason) {
        self.init()
        (self.id, self.reason) = (id, reason)
    }
}

nonisolated extension AlbumList {
    init(id: Int32, page: Page<PhotoAlbum>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension PhotoAlbum {
    init(id: String, name: String, kind: Kind, count: Int32, cover: Photo? = nil) {
        self.init()
        (self.id, self.name, self.kind, self.count) = (id, name, kind, count)
        if let cover { self.cover = cover }
    }
}

nonisolated extension PhotoList {
    init(id: Int32, page: Page<Photo>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension Photo {
    init(id: String, path: String, taken: Int64, size: Int64, type: String? = nil, width: Int32? = nil, height: Int32? = nil) {
        self.init()
        (self.id, self.path, self.taken, self.size) = (id, path, taken, size)
        if let type { self.type = type }
        if let width { self.width = width }
        if let height { self.height = height }
    }
}

nonisolated extension Thumbnail {
    init(id: Int32, jpeg: Data) {
        self.init()
        (self.id, self.jpeg) = (id, jpeg)
    }
}

nonisolated extension NotificationSync {
    init(access: Bool, ids: [String]) {
        self.init()
        (self.access, self.ids) = (access, ids)
    }
}

nonisolated extension PhoneNotification {
    init(
        id: String, revision: String, app: App, title: String, text: String, avatar: String? = nil, messages: [Message] = [],
        time: Int64, alerts: Bool, clearable: Bool, actions: [Action] = []
    ) {
        self.init()
        (self.id, self.revision, self.app, self.title, self.text) = (id, revision, app, title, text)
        (self.messages, self.time, self.alerts, self.clearable, self.actions) = (messages, time, alerts, clearable, actions)
        if let avatar { self.avatar = avatar }
    }
}

nonisolated extension PhoneNotification.App {
    init(id: String, name: String, icon: String? = nil) {
        self.init()
        (self.id, self.name) = (id, name)
        if let icon { self.icon = icon }
    }
}

nonisolated extension PhoneNotification.Message {
    init(sender: String?, text: String, time: Int64, mine: Bool) {
        self.init()
        (self.text, self.time, self.mine) = (text, time, mine)
        if let sender { self.sender = sender }
    }
}

nonisolated extension PhoneNotification.Action {
    init(id: Int32, title: String, kind: Kind, choices: [String] = []) {
        self.init()
        (self.id, self.title, self.kind, self.choices) = (id, title, kind, choices)
    }
}

nonisolated extension NotificationsRemoved {
    init(ids: [String]) {
        self.init()
        self.ids = ids
    }
}

nonisolated extension NotificationResult {
    init(request: Int32, failure: Failure? = nil) {
        self.init()
        self.request = request
        if let failure { self.failure = failure }
    }
}

nonisolated extension NotificationImage {
    init(id: String, png: Data?) {
        self.init()
        self.id = id
        if let png { self.png = png }
    }
}

nonisolated extension TextsChange {
    init(access: Bool) {
        self.init()
        self.access = access
    }
}

nonisolated extension ConversationList {
    init(id: Int32, page: Page<Conversation>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension Conversation {
    init(id: String, recipients: [Recipient], text: TextMessage, unread: Int32, canReply: Bool) {
        self.init()
        (self.id, self.recipients, self.text, self.unread, self.canReply) = (id, recipients, text, unread, canReply)
    }
}

nonisolated extension Conversation.Recipient {
    init(number: String, name: String? = nil) {
        self.init()
        self.number = number
        if let name { self.name = name }
    }
}

nonisolated extension TextList {
    init(id: Int32, page: Page<TextMessage>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension TextMessage {
    init(id: String, text: String, time: Int64, mine: Bool, state: State = .unspecified) {
        self.init()
        (self.id, self.text, self.time, self.mine, self.state) = (id, text, time, mine, state)
    }
}

nonisolated extension ContactList {
    init(id: Int32, page: Page<PhoneContact>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension PhoneContact {
    init(name: String, number: String, type: String? = nil) {
        self.init()
        (self.name, self.number) = (name, number)
        if let type { self.type = type }
    }
}

nonisolated extension SendTextResult {
    init(request: Int32, conversation: String? = nil, failure: Failure? = nil) {
        self.init()
        self.request = request
        if let conversation { self.conversation = conversation }
        if let failure { self.failure = failure }
    }
}

nonisolated extension CallState {
    init(access: Bool, calls: [PhoneCall] = [], history: Int32 = 0, allowsAudio: Bool = false, audio: CallAudio? = nil) {
        self.init()
        (self.access, self.calls, self.history, audioAccess) = (access, calls, history, allowsAudio)
        if let audio { self.audio = audio }
    }
}

nonisolated extension PhoneCall {
    init(id: String, number: String? = nil, name: String? = nil, state: State, seconds: Int32? = nil, actions: [CallAction] = []) {
        self.init()
        (self.id, self.state, self.actions) = (id, state, actions)
        if let number { self.number = number }
        if let name { self.name = name }
        if let seconds { self.seconds = seconds }
    }
}

nonisolated extension CallAudio {
    init(muted: Bool, devices: [Device], device: String? = nil) {
        self.init()
        (self.muted, self.devices) = (muted, devices)
        if let device { self.device = device }
    }
}

nonisolated extension CallAudio.Device {
    init(id: String, name: String, kind: CallAudio.Kind) {
        self.init()
        (self.id, self.name, self.kind) = (id, name, kind)
    }
}

nonisolated extension CallList {
    init(id: Int32, page: Page<CallRecord>) {
        self.init()
        (self.id, items, total) = (id, page.items, Int32(page.total))
        if let cursor = page.next { next = cursor }
    }
}

nonisolated extension CallRecord {
    init(id: String, number: String? = nil, name: String? = nil, kind: Kind, time: Int64, seconds: Int32 = 0) {
        self.init()
        (self.id, self.kind, self.time, self.seconds) = (id, kind, time, seconds)
        if let number { self.number = number }
        if let name { self.name = name }
    }
}

nonisolated extension CallResult {
    init(request: Int32, failure: Failure? = nil) {
        self.init()
        self.request = request
        if let failure { self.failure = failure }
    }
}

nonisolated extension ClipboardState {
    init(access: Bool) {
        self.init()
        self.access = access
    }
}

nonisolated extension ClipboardText {
    init(id: Int64, text: String, seconds: Int64 = 0, tooLong: Bool = false) {
        self.init()
        (self.id, self.text, self.seconds, self.tooLong) = (id, text, seconds, tooLong)
    }
}
