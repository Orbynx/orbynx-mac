import Foundation
import Testing
@testable import orbynx_mac

/// The bytes are a shared contract with Android: keep both apps' vectors equal.
@Suite("PeerMessage")
struct PeerMessageTests {
    nonisolated static let phone = DeviceDescription(id: "phone-1", name: "Pixel 9", model: "Google Pixel 9", os: "Android 17", kind: "phone")
    static let phoneJSON = #"{"id":"phone-1","name":"Pixel 9","model":"Google Pixel 9","os":"Android 17","kind":"phone"}"#
    static let sessionId = UUID(uuidString: "6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b")!

    nonisolated static let day = ScreenTime.Day(
        date: "2026-12-23", seconds: 5400, hours: (0..<24).map { $0 == 9 ? 3600 : $0 == 10 ? 1800 : 0 },
        apps: [.init(id: "com.example.reader", name: "Reader", seconds: 4000), .init(id: "com.example.maps", name: "Maps", seconds: 1400)]
    )
    static let dayJSON = #"{"date":"2026-12-23","seconds":5400,"hours":[0,0,0,0,0,0,0,0,0,3600,1800,0,0,0,0,0,0,0,0,0,0,0,0,0],"apps":[{"id":"com.example.reader","name":"Reader","seconds":4000},{"id":"com.example.maps","name":"Maps","seconds":1400}]}"#

    nonisolated static let folder = FileEntry(name: "Trips", kind: .folder, modified: 1_798_000_000, items: 12)
    nonisolated static let photo = FileEntry(name: "IMG_2.jpg", kind: .file, modified: 1_798_000_001, size: 5_000_000_000, type: "image/jpeg")

    nonisolated static let chatId = "00112233445566778899aabbccddeeff"
    nonisolated static let mailId = "ffeeddccbbaa99887766554433221100"
    nonisolated static let icon = String(repeating: "1", count: 32)
    nonisolated static let chat = PhoneNotification(
        id: chatId, revision: "0123456789abcdef", app: .init(id: "com.example.chat", name: "Chat", icon: icon),
        title: "Maya", text: "See you at 7?", avatar: String(repeating: "2", count: 32),
        messages: [
            .init(sender: "Maya", text: "See you at 7? 👩‍💻", time: 1_798_100_000, mine: false),
            .init(sender: nil, text: "Yes", time: 1_798_100_060, mine: true),
        ],
        time: 1_798_100_060, alerts: true, clearable: true,
        actions: [.init(id: 0, title: "Reply", kind: .reply, choices: ["Yes", "On my way"]), .init(id: 2, title: "Mark as read", kind: .button)]
    )
    static let chatJSON = #"{"id":"00112233445566778899aabbccddeeff","revision":"0123456789abcdef","app":{"id":"com.example.chat","name":"Chat","icon":"11111111111111111111111111111111"},"title":"Maya","text":"See you at 7?","avatar":"22222222222222222222222222222222","messages":[{"sender":"Maya","text":"See you at 7? 👩‍💻","time":1798100000,"mine":false},{"text":"Yes","time":1798100060,"mine":true}],"time":1798100060,"alerts":true,"clearable":true,"actions":[{"id":0,"title":"Reply","kind":"reply","choices":["Yes","On my way"]},{"id":2,"title":"Mark as read","kind":"button"}]}"#
    nonisolated static let mail = PhoneNotification(
        id: mailId, revision: "fedcba9876543210", app: .init(id: "com.example.mail", name: "Mail"), title: "Invoice", text: "",
        time: 1_798_100_001, alerts: false, clearable: false
    )
    static let mailJSON = #"{"id":"ffeeddccbbaa99887766554433221100","revision":"fedcba9876543210","app":{"id":"com.example.mail","name":"Mail"},"title":"Invoice","text":"","messages":[],"time":1798100001,"alerts":false,"clearable":false,"actions":[]}"#

    /// Every message, with its type byte and JSON body.
    static let vectors: [(PeerMessage, UInt8, String)] = [
        (.pairRequest(sessionId: sessionId, device: phone), 0x01, #"{"sid":"6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b","device":\#(phoneJSON)}"#),
        (.pairDetails(phone), 0x02, phoneJSON),
        (.pairConfirm, 0x03, ""),
        (.pairAccept, 0x04, ""),
        (.pairStored, 0x05, ""),
        (.pairReject(.declined), 0x06, #"{"reason":"declined"}"#),
        (.pairReject(.expired), 0x06, #"{"reason":"expired"}"#),
        (.pairReject(.refused), 0x06, #"{"reason":"refused"}"#),
        (.hello(phone), 0x10, phoneJSON),
        (.ping, 0x11, ""),
        (.pong, 0x12, ""),
        (.notLinked, 0x13, ""),
        (.subscribe(["battery", "screenTime"]), 0x14, #"{"topics":["battery","screenTime"]}"#),
        (.battery(.init(level: 82, state: .charging, source: .usb)), 0x15, #"{"level":82,"state":"charging","source":"usb"}"#),
        (.battery(.init(level: 80, state: .notCharging, source: .wireless)), 0x15, #"{"level":80,"state":"notCharging","source":"wireless"}"#),
        (.battery(.init(level: 7, state: .discharging)), 0x15, #"{"level":7,"state":"discharging"}"#),
        (.screenTime(.init(access: false, days: [])), 0x16, #"{"access":false,"days":[]}"#),
        (.screenTime(.init(access: true, days: [day])), 0x16, #"{"access":true,"days":[\#(dayJSON)]}"#),
        (.listFiles(.init(id: 1, path: "", page: .init(limit: 100))), 0x17, #"{"id":1,"path":"","page":{"limit":100}}"#),
        (.listFiles(.init(id: 2, path: "DCIM/Camera", page: .init(limit: 100, cursor: "fIMG_1.jpg"))), 0x17,
         #"{"id":2,"path":"DCIM/Camera","page":{"limit":100,"cursor":"fIMG_1.jpg"}}"#),
        (.files(.init(id: 2, page: .init(items: [folder, photo], next: "fIMG_2.jpg", total: 240))), 0x18,
         #"{"id":2,"page":{"items":[{"name":"Trips","kind":"folder","modified":1798000000,"items":12},{"name":"IMG_2.jpg","kind":"file","modified":1798000001,"size":5000000000,"type":"image/jpeg"}],"next":"fIMG_2.jpg","total":240}}"#),
        (.files(.init(id: 3, page: .init(items: [], total: 0))), 0x18, #"{"id":3,"page":{"items":[],"total":0}}"#),
        (.filesFailed(.init(id: 4, reason: .noAccess)), 0x19, #"{"id":4,"reason":"noAccess"}"#),
        (.filesFailed(.init(id: 5, reason: .notFound)), 0x19, #"{"id":5,"reason":"notFound"}"#),
        (.filesFailed(.init(id: 6, reason: .unreadable)), 0x19, #"{"id":6,"reason":"unreadable"}"#),
        (.downloadFile(.init(id: 7, path: "DCIM/IMG_2.jpg", offset: 4_000_000_000)), 0x1A, #"{"id":7,"path":"DCIM/IMG_2.jpg","offset":4000000000}"#),
        (.fileStart(.init(id: 7, size: 5_000_000_000, modified: 1_798_000_001)), 0x1B, #"{"id":7,"size":5000000000,"modified":1798000001}"#),
        (.fileEnd(id: 7), 0x1D, #"{"id":7}"#),
        (.downloadFailed(.init(id: 8, reason: .noAccess)), 0x1E, #"{"id":8,"reason":"noAccess"}"#),
        (.downloadFailed(.init(id: 8, reason: .notFound)), 0x1E, #"{"id":8,"reason":"notFound"}"#),
        (.downloadFailed(.init(id: 8, reason: .unreadable)), 0x1E, #"{"id":8,"reason":"unreadable"}"#),
        (.downloadFailed(.init(id: 8, reason: .changed)), 0x1E, #"{"id":8,"reason":"changed"}"#),
        (.cancelDownload(id: 7), 0x1F, #"{"id":7}"#),
        (.notificationSync(.init(access: true, ids: [chatId, mailId])), 0x20, #"{"access":true,"ids":["\#(chatId)","\#(mailId)"]}"#),
        (.notificationSync(.init(access: false, ids: [])), 0x20, #"{"access":false,"ids":[]}"#),
        (.notificationPosted(chat), 0x21, chatJSON),
        (.notificationPosted(mail), 0x21, mailJSON),
        (.notificationsRemoved([chatId]), 0x22, #"{"ids":["\#(chatId)"]}"#),
        (.clearNotifications(.init(request: 1, ids: [chatId])), 0x23, #"{"request":1,"ids":["\#(chatId)"]}"#),
        (.pressNotification(.init(request: 2, id: chatId, revision: "0123456789abcdef", action: 0, text: "On my way")), 0x24,
         #"{"request":2,"id":"\#(chatId)","revision":"0123456789abcdef","action":0,"text":"On my way"}"#),
        (.pressNotification(.init(request: 3, id: chatId, revision: "0123456789abcdef", action: 2, text: nil)), 0x24,
         #"{"request":3,"id":"\#(chatId)","revision":"0123456789abcdef","action":2}"#),
        (.snoozeNotification(.init(request: 4, id: chatId, minutes: 60)), 0x25, #"{"request":4,"id":"\#(chatId)","minutes":60}"#),
        (.notificationResult(.init(request: 1)), 0x26, #"{"request":1}"#),
        (.notificationResult(.init(request: 1, failure: .noAccess)), 0x26, #"{"request":1,"failure":"noAccess"}"#),
        (.notificationResult(.init(request: 1, failure: .gone)), 0x26, #"{"request":1,"failure":"gone"}"#),
        (.notificationResult(.init(request: 1, failure: .changed)), 0x26, #"{"request":1,"failure":"changed"}"#),
        (.notificationResult(.init(request: 1, failure: .locked)), 0x26, #"{"request":1,"failure":"locked"}"#),
        (.notificationResult(.init(request: 1, failure: .failed)), 0x26, #"{"request":1,"failure":"failed"}"#),
        (.loadImage(id: icon), 0x27, #"{"id":"\#(icon)"}"#),
        (.image(.init(id: icon, png: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))), 0x28, #"{"id":"\#(icon)","png":"iVBORw0KGgo="}"#),
        (.image(.init(id: icon, png: nil)), 0x28, #"{"id":"\#(icon)"}"#),
        (.downloadFile(.init(id: 9, path: "DCIM/IMG_2.jpg", offset: 4, urgent: true)), 0x1A,
         #"{"id":9,"path":"DCIM/IMG_2.jpg","offset":4,"urgent":true}"#),
        (.listPhotos(.init(id: 10, page: .init(limit: 200))), 0x29, #"{"id":10,"page":{"limit":200}}"#),
        (.photos(.init(id: 10, page: .init(items: [
            .init(id: "42", path: "DCIM/Camera/IMG_2.jpg", taken: 1_798_000_001, size: 5_000_000, type: "image/jpeg", width: 3000, height: 4000),
            .init(id: "7", path: "Pictures/a.webp", taken: 1_798_000_000, size: 9),
        ], next: "1798000000:7", total: 240))), 0x2A,
         #"{"id":10,"page":{"items":[{"id":"42","path":"DCIM/Camera/IMG_2.jpg","taken":1798000001,"size":5000000,"type":"image/jpeg","width":3000,"height":4000},{"id":"7","path":"Pictures/a.webp","taken":1798000000,"size":9}],"next":"1798000000:7","total":240}}"#),
        (.loadThumbnail(.init(id: 11, photo: "42")), 0x2B, #"{"id":11,"photo":"42"}"#),
        (.listPhotos(.init(id: 12, page: .init(limit: 200), album: "DCIM/Trips")), 0x29, #"{"id":12,"page":{"limit":200},"album":"DCIM/Trips"}"#),
        (.listAlbums(.init(id: 13, page: .init(limit: 200, cursor: "/camera"))), 0x2D, #"{"id":13,"page":{"limit":200,"cursor":"/camera"}}"#),
        (.albums(.init(id: 13, page: .init(items: [
            .init(id: "/recents", name: "Recents", kind: .recents, count: 1204, cover: .init(id: "7", path: "Pictures/a.webp", taken: 1_798_000_000, size: 9)),
            .init(id: "/camera", name: "Camera", kind: .camera, count: 1, cover: .init(id: "7", path: "Pictures/a.webp", taken: 1_798_000_000, size: 9)),
            .init(id: "/favorites", name: "Favorites", kind: .favorites, count: 0),
            .init(id: "/screenshots", name: "Screenshots", kind: .screenshots, count: 0),
            .init(id: "DCIM/Trips", name: "Trips", kind: .folder, count: 0),
        ], next: "DCIM/Trips", total: 9))), 0x2E,
         #"{"id":13,"page":{"items":[{"id":"/recents","name":"Recents","kind":"recents","count":1204,"cover":{"id":"7","path":"Pictures/a.webp","taken":1798000000,"size":9}},{"id":"/camera","name":"Camera","kind":"camera","count":1,"cover":{"id":"7","path":"Pictures/a.webp","taken":1798000000,"size":9}},{"id":"/favorites","name":"Favorites","kind":"favorites","count":0},{"id":"/screenshots","name":"Screenshots","kind":"screenshots","count":0},{"id":"DCIM/Trips","name":"Trips","kind":"folder","count":0}],"next":"DCIM/Trips","total":9}}"#),
        (.textsChanged(.init(access: true)), 0x37, #"{"access":true}"#),
        (.markRead(.init(conversation: "3", text: "42")), 0x38, #"{"conversation":"3","text":"42"}"#),
        (.listConversations(.init(id: 14, page: .init(limit: 100))), 0x2F, #"{"id":14,"page":{"limit":100}}"#),
        (.listConversations(.init(id: 15, page: .init(limit: 100, cursor: "1798100000000:3"), query: "maya")), 0x2F,
         #"{"id":15,"page":{"limit":100,"cursor":"1798100000000:3"},"query":"maya"}"#),
        (.conversations(.init(id: 15, page: .init(items: [
            .init(
                id: "3", recipients: [.init(number: "+15550100", name: "Maya")],
                text: .init(id: "42", text: "See you at 7? 👩‍💻", time: 1_798_100_000, mine: false), unread: 2, canReply: true
            ),
            .init(id: "9", recipients: [.init(number: "AD-MYBANK")], text: .init(id: "7", text: "Hi", time: 1_798_000_000, mine: true, state: .failed), unread: 0, canReply: false),
        ], next: "1798000000000:9", total: 12))), 0x30,
         #"{"id":15,"page":{"items":[{"id":"3","recipients":[{"number":"+15550100","name":"Maya"}],"text":{"id":"42","text":"See you at 7? 👩‍💻","time":1798100000,"mine":false},"unread":2,"canReply":true},{"id":"9","recipients":[{"number":"AD-MYBANK"}],"text":{"id":"7","text":"Hi","time":1798000000,"mine":true,"state":"failed"},"unread":0,"canReply":false}],"next":"1798000000000:9","total":12}}"#),
        (.listTexts(.init(id: 16, conversation: "3", page: .init(limit: 100))), 0x31, #"{"id":16,"conversation":"3","page":{"limit":100}}"#),
        (.texts(.init(id: 16, page: .init(items: [.init(id: "43", text: "Yes", time: 1_798_100_001, mine: true, state: .sending)], total: 1))), 0x32,
         #"{"id":16,"page":{"items":[{"id":"43","text":"Yes","time":1798100001,"mine":true,"state":"sending"}],"total":1}}"#),
        (.listContacts(.init(id: 17, page: .init(limit: 50), query: "ma")), 0x33, #"{"id":17,"page":{"limit":50},"query":"ma"}"#),
        (.contacts(.init(id: 17, page: .init(items: [
            .init(name: "Maya", number: "+1 555-0100", type: "Mobile"), .init(name: "Max", number: "5550101"),
        ], total: 2))), 0x34,
         #"{"id":17,"page":{"items":[{"name":"Maya","number":"+1 555-0100","type":"Mobile"},{"name":"Max","number":"5550101"}],"total":2}}"#),
        (.sendText(.init(request: 5, to: "+15550100", text: "On my way")), 0x35, #"{"request":5,"to":"+15550100","text":"On my way"}"#),
        (.textResult(.init(request: 5, conversation: "3")), 0x36, #"{"request":5,"conversation":"3"}"#),
        (.textResult(.init(request: 5, failure: .noAccess)), 0x36, #"{"request":5,"failure":"noAccess"}"#),
        (.textResult(.init(request: 5, failure: .noService)), 0x36, #"{"request":5,"failure":"noService"}"#),
        (.textResult(.init(request: 5, failure: .failed)), 0x36, #"{"request":5,"failure":"failed"}"#),
        (.textResult(.init(request: 5, failure: .unconfirmed)), 0x36, #"{"request":5,"failure":"unconfirmed"}"#),
    ]

    private func bytes(_ type: UInt8, _ body: String) -> Data { [type] + Data(body.utf8) }

    @Test(arguments: vectors)
    func matchesTheContract(message: PeerMessage, type: UInt8, body: String) throws {
        #expect(try PeerMessage(decoding: bytes(type, body)) == message)

        let encoded = try message.encoded()
        #expect(encoded.first == type)
        // JSON objects have no key order, so compare the parsed bodies.
        if body.isEmpty {
            #expect(encoded.count == 1)
        } else {
            let sent = try JSONSerialization.jsonObject(with: encoded.dropFirst()) as? NSDictionary
            #expect(try sent == JSONSerialization.jsonObject(with: Data(body.utf8)) as? NSDictionary)
        }
    }

    @Test func theBytesOfAFileMatchTheContract() throws {
        let golden = Data([0x1C, 1, 2, 3, 5]) + Data("hello".utf8)
        let message = PeerMessage.fileData(.init(id: 0x01020305, bytes: Data("hello".utf8)))
        #expect(try message.encoded() == golden)
        #expect(try PeerMessage(decoding: golden) == message)
        #expect(try PeerMessage(decoding: (Data([9]) + golden).dropFirst()) == message, "a slice")
    }

    @Test func theBytesOfAThumbnailMatchTheContract() throws {
        let golden = Data([0x2C, 1, 2, 3, 5]) + Data("hello".utf8)
        let message = PeerMessage.thumbnail(.init(id: 0x01020305, jpeg: Data("hello".utf8)))
        #expect(try message.encoded() == golden)
        #expect(try PeerMessage(decoding: golden) == message)
        #expect(try PeerMessage(decoding: Data([0x2C, 0, 0, 0, 1])) == .thumbnail(.init(id: 1, jpeg: Data())), "no thumbnail")
    }

    @Test func ignoresUnknownFields() throws {
        #expect(try PeerMessage(decoding: bytes(0x06, #"{"reason":"expired","later":1}"#)) == .pairReject(.expired))
    }

    @Test func readsAnUnknownReasonAsRefused() throws {
        #expect(try PeerMessage(decoding: bytes(0x06, #"{"reason":"new-reason"}"#)) == .pairReject(.refused))
    }

    /// A newer phone may know more reasons.
    @Test func readsAnUnknownFileFailureAsUnreadable() throws {
        #expect(try PeerMessage(decoding: bytes(0x19, #"{"id":1,"reason":"new"}"#)) == .filesFailed(.init(id: 1, reason: .unreadable)))
        #expect(try PeerMessage(decoding: bytes(0x1E, #"{"id":1,"reason":"new"}"#)) == .downloadFailed(.init(id: 1, reason: .unreadable)))
    }

    @Test func readsAnUnknownNotificationFailureAndAction() throws {
        #expect(try PeerMessage(decoding: bytes(0x26, #"{"request":1,"failure":"new"}"#)) == .notificationResult(.init(request: 1, failure: .failed)))
        let json = Self.chatJSON.replacing(#""kind":"button""#, with: #""kind":"new""#)
        guard case .notificationPosted(let posted) = try PeerMessage(decoding: bytes(0x21, json)) else { return #expect(Bool(false)) }
        #expect(posted.actions.map(\.kind) == [.reply, .unknown])
    }

    @Test func readsAnUnknownTextStateAndFailure() throws {
        #expect(try PeerMessage(decoding: bytes(0x36, #"{"request":1,"failure":"new"}"#)) == .textResult(.init(request: 1, failure: .failed)))
        let texts = try PeerMessage(decoding: bytes(0x32, #"{"id":1,"page":{"items":[{"id":"1","text":"a","time":1,"mine":true,"state":"new"}],"total":1}}"#))
        #expect(texts == .texts(.init(id: 1, page: .init(items: [.init(id: "1", text: "a", time: 1, mine: true)], total: 1))))
    }

    /// A newer phone may know more states and sources.
    @Test func readsAnUnknownBatteryStateAndSource() throws {
        #expect(try PeerMessage(decoding: bytes(0x15, #"{"level":5,"state":"new","source":"new"}"#)) == .battery(.init(level: 5, state: .unknown)))
    }

    @Test(arguments: [
        (0x00, ""), (0x07, "{}"), (0x0F, ""), (0x39, ""), (0xFF, ""), // unknown types
        (0x01, ""), (0x01, "{}"), (0x01, "not json"),
        (0x01, #"{"sid":"not-a-uuid","device":\#(phoneJSON)}"#),
        (0x01, #"{"sid":"6F1E2D3C-4B5A-4978-8A6B-5C4D3E2F1A0B","device":\#(phoneJSON)}"#), // uppercase
        (0x02, #"{"id":"phone-1"}"#), (0x02, #"{"id":1,"name":"a","model":"b","os":"c","kind":"phone"}"#),
        (0x06, ""), (0x06, "{}"),
        (0x10, ""), (0x10, #"{"id":"phone-1"}"#),
        (0x14, ""), (0x14, "{}"), (0x14, #"{"topics":"battery"}"#),
        (0x15, ""), (0x15, #"{"level":82}"#), (0x15, #"{"level":"full","state":"full"}"#),
        (0x16, ""), (0x16, #"{"access":true}"#), (0x16, #"{"access":true,"days":[{"date":"2026-12-23"}]}"#),
        (0x17, ""), (0x17, #"{"id":1,"path":""}"#), (0x17, #"{"id":1,"path":"","page":{"cursor":"a"}}"#),
        (0x17, #"{"id":"1","path":null,"page":{"limit":1}}"#),
        (0x18, ""), (0x18, #"{"id":1}"#), (0x18, #"{"id":1,"page":{"items":[]}}"#),
        (0x18, #"{"id":1,"page":{"items":[{"name":"a","kind":"link","modified":1}],"total":1}}"#),
        (0x19, ""), (0x19, #"{"id":1}"#),
        (0x1A, ""), (0x1A, #"{"id":1}"#), (0x1A, #"{"id":1,"path":"a","offset":"x"}"#),
        (0x1B, ""), (0x1B, #"{"id":1,"size":5}"#),
        (0x1C, ""), (0x1C, "\0\0\0"), (0x1C, "\0\0\0\u{1}"), // no bytes
        (0x1D, ""), (0x1D, "{}"),
        (0x1E, ""), (0x1E, #"{"id":1}"#),
        (0x1F, ""), (0x1F, #"{"id":null}"#),
        (0x20, ""),
        (0x20, #"{"access":true}"#),
        (0x21, ""),
        (0x21, #"{"id":"a"}"#),
        (0x21, #"{"id":"ffeeddccbbaa99887766554433221100","revision":"fedcba9876543210","app":{"id":"com.example.mail","name":"Mail"},"text":"","messages":[],"time":1798100001,"alerts":false,"clearable":false,"actions":[]}"#),
        (0x21, #"{"id":"ffeeddccbbaa99887766554433221100","revision":"fedcba9876543210","app":{"id":"com.example.mail","name":null},"title":"Invoice","text":"","messages":[],"time":1798100001,"alerts":false,"clearable":false,"actions":[]}"#),
        (0x22, ""),
        (0x22, #"{}"#),
        (0x23, ""),
        (0x23, #"{"request":1}"#),
        (0x24, ""),
        (0x24, #"{"request":1,"id":"a","revision":"b"}"#),
        (0x25, ""),
        (0x25, #"{"request":1,"id":"a","minutes":"x"}"#),
        (0x26, ""),
        (0x26, #"{}"#),
        (0x27, ""),
        (0x27, #"{}"#),
        (0x28, ""),
        (0x28, #"{}"#),
        (0x29, ""),
        (0x29, #"{"id":1}"#),
        (0x2A, ""),
        (0x2A, #"{"id":1,"page":{"items":[{"id":"1","path":"a.jpg"}],"total":1}}"#),
        (0x2B, ""),
        (0x2B, #"{"id":1}"#),
        (0x2C, ""), (0x2C, "\0\0\u{1}"), // no whole id
        (0x2D, #"{"id":1}"#), (0x2E, #"{"id":1,"page":{"items":[{"id":"a","name":"a","count":1}],"total":1}}"#), // an album without its kind
        (0x2F, #"{"id":1}"#), (0x30, #"{"id":1,"page":{"items":[{"id":"1","recipients":[],"unread":0,"canReply":true}],"total":1}}"#),
        (0x31, #"{"id":1,"page":{"limit":1}}"#), (0x32, #"{"id":1,"page":{"items":[{"id":"1","text":"a","time":1}],"total":1}}"#),
        (0x33, ""), (0x34, #"{"id":1,"page":{"items":[{"name":"a"}],"total":1}}"#),
        (0x35, #"{"request":1,"text":"a"}"#), (0x36, "{}"), (0x37, "{}"), (0x38, #"{"conversation":"3"}"#),
    ] as [(UInt8, String)])
    func refusesMalformedMessages(type: UInt8, body: String) {
        #expect(throws: SecureChannelError.unexpectedMessage) { try PeerMessage(decoding: bytes(type, body)) }
    }

    @Test func refusesAnEmptyMessage() {
        #expect(throws: SecureChannelError.unexpectedMessage) { try PeerMessage(decoding: Data()) }
    }
}
