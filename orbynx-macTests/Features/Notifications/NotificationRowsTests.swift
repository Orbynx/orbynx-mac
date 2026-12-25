import AppKit
import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("NotificationRows")
struct NotificationRowsTests {
    private func item(_ id: String, app: String, title: String = "", text: String = "", messages: [PhoneNotification.Message] = [], time: Int64 = 0) -> PhoneNotification {
        .init(id: id, revision: "", app: .init(id: app, name: app.uppercased()), title: title, text: text, messages: messages, time: time, alerts: true, clearable: true)
    }

    private var all: [PhoneNotification] { [item("1", app: "chat"), item("2", app: "mail"), item("3", app: "chat"), item("4", app: "chat")] }

    private func describe(_ rows: [NotificationRow]) -> [String] {
        rows.map { row in
            switch row {
            case .card(let notification, let behind): behind == 0 ? notification.id : "\(notification.id)+\(behind)"
            case .end(let app, let count): "end \(app.id) \(count)"
            }
        }
    }

    @Test func eachAppIsOneStack() {
        #expect(all.apps.map { "\($0.id) \($0.count)" } == ["chat 3", "mail 1"])
        #expect(describe(all.rows(open: [])) == ["1+2", "2"])
        #expect(describe(all.rows(open: ["chat", "mail"])) == ["1", "3", "4", "end chat 3", "2"], "one alone has nothing to open")
        #expect([PhoneNotification]().rows(open: ["chat"]).isEmpty)
    }

    @Test func aReplyKeepsItsCardInFront() {
        #expect(describe(all.rows(open: [], front: "4")) == ["4+2", "2"])
        #expect(describe(all.rows(open: [], front: "gone")) == ["1+2", "2"])
    }

    @Test func searchFindsEveryWordAnywhere() {
        let items = [
            item("1", app: "chat", title: "Maya", messages: [.init(sender: "Zoë", text: "See you at the café", time: 0, mine: false)]),
            item("2", app: "mail", title: "Invoice", text: "For December"),
        ]
        func found(_ search: String, app: String? = nil) -> [String] { items.filtered(app: app, search: search).map(\.id) }
        #expect(found("") == ["1", "2"])
        #expect(found("  ") == ["1", "2"])
        #expect(found("CAFE maya") == ["1"], "any case and accent")
        #expect(found("zoe chat") == ["1"])
        #expect(found("december invoice") == ["2"])
        #expect(found("invoice maya").isEmpty)
        #expect(found("invoice", app: "chat").isEmpty)
        #expect(found("", app: "mail") == ["2"])
    }

    @Test func theAgeIsShort() {
        let now = Date(timeIntervalSince1970: 1_798_100_000)
        func age(_ seconds: Int64) -> String { NotificationText.age(of: 1_798_100_000 - seconds, now: now) }
        #expect([-500, 0, 59, 60, 3_599, 3_600, 86_399].map(age) == ["now", "now", "now", "1 min", "59 min", "1 h", "23 h"])
        #expect(age(2 * 86_400) != age(30 * 86_400))
    }

    @Test func theSubtitleSaysHowMany() {
        func subtitle(_ count: Int, _ shown: Int, _ isConnected: Bool = true) -> String {
            NotificationText.subtitle(count: count, shown: shown, deviceName: "Pixel", isConnected: isConnected)
        }
        #expect(subtitle(12, 12) == "12 on Pixel")
        #expect(subtitle(12, 3) == "3 of 12 on Pixel")
        #expect(subtitle(0, 0) == "None on Pixel")
        #expect(subtitle(2, 2, false) == "2 on Pixel, last known")
    }
}

/// Two fingers on the trackpad.
@Suite("CardSwipe")
struct CardSwipeTests {
    private final class Cleared { var ids: [String] = [] }

    private func swipe(over card: String?) -> (CardSwipe, Cleared) {
        let (swipe, cleared) = (CardSwipe(), Cleared())
        swipe.hovered = card
        swipe.onClear = { cleared.ids.append($0) }
        return (swipe, cleared)
    }

    private func move(_ swipe: CardSwipe, _ phase: NSEvent.Phase, _ x: CGFloat, _ y: CGFloat = 0) -> Bool {
        swipe.scrolled(phase: phase, momentum: [], deltaX: x, deltaY: y)
    }

    @Test func farEnoughClearsTheCard() {
        let (swipe, cleared) = swipe(over: "a")
        #expect(move(swipe, .began, 5, 1))
        #expect(move(swipe, .changed, 80, 30), "it stays a swipe")
        swipe.hovered = "b"
        #expect(move(swipe, .changed, 40))
        #expect(swipe.card == "a" && swipe.offset == 125)
        #expect(move(swipe, .ended, 0))
        #expect(cleared.ids == ["a"])
        #expect(swipe.card == nil && swipe.offset == 0)
        #expect(swipe.scrolled(phase: [], momentum: .changed, deltaX: 3, deltaY: 9), "the list must not run on")
    }

    @Test func lettingGoEarlyOrCancellingKeepsIt() {
        for (distance, end) in [(60, NSEvent.Phase.ended), (300, .cancelled)] {
            let (swipe, cleared) = swipe(over: "a")
            _ = move(swipe, .began, 1)
            _ = move(swipe, .changed, CGFloat(distance))
            _ = move(swipe, end, 0)
            #expect(cleared.ids.isEmpty && swipe.card == nil && swipe.offset == 0)
        }
    }

    @Test func scrollingAndOtherDirectionsAreLeftAlone() {
        for (card, x, y) in [("a", 1.0, 4.0), ("a", -8, 0), (nil, 9, 0)] as [(String?, CGFloat, CGFloat)] {
            let (swipe, cleared) = swipe(over: card)
            #expect(!move(swipe, .began, 0), "nothing has moved yet")
            #expect(!move(swipe, .changed, x, y))
            #expect(!move(swipe, .changed, 200), "it stays a scroll")
            #expect(!move(swipe, .ended, 0))
            #expect(cleared.ids.isEmpty && swipe.card == nil)
        }
    }

    @Test func neverMovesToTheLeft() {
        let (swipe, _) = swipe(over: "a")
        _ = move(swipe, .began, 5)
        _ = move(swipe, .changed, -90)
        #expect(swipe.offset == 0)
    }
}
