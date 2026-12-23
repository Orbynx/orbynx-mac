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

    @Test func ignoresUnknownFields() throws {
        #expect(try PeerMessage(decoding: bytes(0x06, #"{"reason":"expired","later":1}"#)) == .pairReject(.expired))
    }

    @Test func readsAnUnknownReasonAsRefused() throws {
        #expect(try PeerMessage(decoding: bytes(0x06, #"{"reason":"new-reason"}"#)) == .pairReject(.refused))
    }

    /// A newer phone may know more reasons.
    @Test func readsAnUnknownFileFailureAsUnreadable() throws {
        #expect(try PeerMessage(decoding: bytes(0x19, #"{"id":1,"reason":"new"}"#)) == .filesFailed(.init(id: 1, reason: .unreadable)))
    }

    /// A newer phone may know more states and sources.
    @Test func readsAnUnknownBatteryStateAndSource() throws {
        #expect(try PeerMessage(decoding: bytes(0x15, #"{"level":5,"state":"new","source":"new"}"#)) == .battery(.init(level: 5, state: .unknown)))
    }

    @Test(arguments: [
        (0x00, ""), (0x07, "{}"), (0x0F, ""), (0x1A, ""), (0xFF, ""), // unknown types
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
    ] as [(UInt8, String)])
    func refusesMalformedMessages(type: UInt8, body: String) {
        #expect(throws: SecureChannelError.unexpectedMessage) { try PeerMessage(decoding: bytes(type, body)) }
    }

    @Test func refusesAnEmptyMessage() {
        #expect(throws: SecureChannelError.unexpectedMessage) { try PeerMessage(decoding: Data()) }
    }
}
