import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("NotificationMessages")
struct NotificationMessagesTests {
    typealias Item = PhoneNotification
    private static let id = PeerMessageTests.chatId

    private func item(
        id: String = id, revision: String = "0123456789abcdef", app: Item.App = .init(id: "a", name: "A"), title: String = "", text: String = "",
        avatar: String? = nil, messages: [Item.Message] = [], actions: [Item.Action] = []
    ) -> Item {
        .init(id: id, revision: revision, app: app, title: title, text: text, avatar: avatar, messages: messages, time: 1, alerts: true, clearable: true, actions: actions)
    }

    private func message(_ text: String = "a", sender: String? = nil) -> Item.Message { .init(sender: sender, text: text, time: 1, mine: false) }

    @Test func notificationsAtTheLimitsAreValid() {
        let emoji = "😀"
        #expect(PeerMessageTests.chat.isValid && PeerMessageTests.mail.isValid)
        #expect(item(
            title: String(repeating: emoji, count: 200), text: String(repeating: emoji, count: 4_000),
            messages: Array(repeating: message(String(repeating: emoji, count: 1_000)), count: 10),
            actions: (0..<5).map { .init(id: $0, title: "a", kind: .reply, choices: Array(repeating: "a", count: 5)) }
        ).isValid)
    }

    @Test func notificationsOutsideTheContractAreInvalid() {
        let long = String(repeating: "a", count: 101)
        for (index, bad) in [
            item(id: "a"), item(id: Self.id.uppercased()), item(revision: ""), item(app: .init(id: "", name: "A")), item(app: .init(id: "a", name: "")),
            item(app: .init(id: "a", name: long)), item(app: .init(id: "a", name: "A", icon: "../x")), item(avatar: "x"),
            item(title: String(repeating: "a", count: 201)), item(text: String(repeating: "a", count: 4_001)),
            item(messages: Array(repeating: message(), count: 11)), item(messages: [message(String(repeating: "a", count: 1_001))]),
            item(messages: [message(sender: long)]),
            item(actions: (0..<6).map { .init(id: $0, title: "a", kind: .button) }),
            item(actions: [.init(id: 1, title: "a", kind: .button), .init(id: 1, title: "b", kind: .button)]),
            item(actions: [.init(id: 1, title: "", kind: .button)]), item(actions: [.init(id: 1, title: "a", kind: .reply, choices: [""])]),
            item(actions: [.init(id: 1, title: "a", kind: .reply, choices: Array(repeating: "a", count: 6))]),
        ].enumerated() {
            #expect(!bad.isValid, "case \(index)")
        }
    }

    @Test func listsAndImagesOutsideTheContractAreInvalid() {
        let ids = (0..<201).map { String(format: "%032x", $0) }
        #expect(NotificationSync(access: true, ids: Array(ids.prefix(200))).isValid)
        #expect(!NotificationSync(access: true, ids: ids).isValid)
        #expect(!NotificationSync(access: true, ids: [ids[0], ids[0]]).isValid)
        #expect(!NotificationSync(access: true, ids: ["a"]).isValid)
        #expect(NotificationImage(id: ids[0], png: Data(count: 40_000)).isValid)
        #expect(!NotificationImage(id: ids[0], png: Data(count: 40_001)).isValid)
        #expect(!NotificationImage(id: "a", png: nil).isValid)
    }
}
