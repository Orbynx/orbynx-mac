import Foundation
import OrbynxProtocol
import SwiftProtobuf
import Testing
@testable import orbynx_mac

/// The bytes are a shared contract with Android.
@Suite("PeerMessage")
struct PeerMessageTests {
    nonisolated static let phone = DeviceDescription(id: "phone-1", name: "Pixel 9", model: "Google Pixel 9", os: "Android 17", kind: .phone)
    static let sessionId = UUID(uuidString: "6f1e2d3c-4b5a-4978-8a6b-5c4d3e2f1a0b")!

    nonisolated static let day = ScreenTime.Day(
        date: "2026-12-23", seconds: 5400, hours: (0..<24).map { $0 == 9 ? 3600 : $0 == 10 ? 1800 : 0 },
        apps: [.init(id: "com.example.reader", name: "Reader", seconds: 4000), .init(id: "com.example.maps", name: "Maps", seconds: 1400)]
    )

    nonisolated static let folder = FileEntry(name: "Trips", kind: .folder, modified: 1_798_000_000, items: 12)
    nonisolated static let photo = FileEntry(name: "IMG_2.jpg", kind: .file, modified: 1_798_000_001, size: 5_000_000_000, type: "image/jpeg")
    nonisolated static let smallPhoto = Photo(id: "7", path: "Pictures/a.webp", taken: 1_798_000_000, size: 9)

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
    nonisolated static let mail = PhoneNotification(
        id: mailId, revision: "fedcba9876543210", app: .init(id: "com.example.mail", name: "Mail"), title: "Invoice", text: "",
        time: 1_798_100_001, alerts: false, clearable: false
    )

    nonisolated static let callState = CallState(
        access: true,
        calls: [
            .init(id: "c1", number: "+15550100", name: "Maya", state: .active, seconds: 0, actions: [.end, .hold]),
            .init(id: "c2", state: .ringing, actions: [.answer, .decline]),
        ],
        history: 3, allowsAudio: true,
        audio: .init(muted: true, devices: [.init(id: "e1", name: "Phone", kind: .earpiece), .init(id: "b1", name: "Buds", kind: .bluetooth)], device: "b1")
    )

    nonisolated static let offerId: Int64 = 0x7000_0000_0000_0001

    /// By the names in `PeerMessageVectors`.
    static let messages: [String: PeerMessage.Content] = [
        "pair_request": .pairRequest(.init(sessionId: sessionId, device: phone)),
        "pair_details": .pairDetails(.init(id: "mac-1", name: "MacBook", model: "Mac16,1", os: "macOS 27.2", kind: .computer)),
        "pair_confirm": .pairConfirm(.init()),
        "pair_accept": .pairAccept(.init()),
        "pair_stored": .pairStored(.init()),
        "pair_reject_declined": .pairReject(.init(reason: .declined)),
        "pair_reject_expired": .pairReject(.init(reason: .expired)),
        "pair_reject_refused": .pairReject(.init(reason: .refused)),
        "hello": .hello(phone),
        "hello_tablet": .hello(.init(id: "tablet-1", name: "Tab", model: "Google Tab", os: "Android 17", kind: .tablet)),
        "ping": .ping(.init()),
        "pong": .pong(.init()),
        "not_linked": .notLinked(.init()),
        "subscribe": .subscribe(.init(topics: [.battery, .screenTime, .notifications, .texts, .mirroring])),
        "battery_charging": .battery(.init(level: 82, state: .charging, source: .usb)),
        "battery_not_charging": .battery(.init(level: 80, state: .notCharging, source: .wireless)),
        "battery_full": .battery(.init(level: 100, state: .full, source: .ac)),
        "battery_dock": .battery(.init(level: 50, state: .charging, source: .dock)),
        "battery_discharging": .battery(.init(level: 7, state: .discharging)),
        "battery_empty": .battery(.init(level: 0, state: .unspecified)),
        "screen_time_no_access": .screenTime(.init(access: false, days: [])),
        "screen_time": .screenTime(.init(access: true, days: [day])),
    ].merging(fileMessages) { $1 }.merging(notificationMessages) { $1 }.merging(photoMessages) { $1 }.merging(textMessages) { $1 }.merging(mirrorMessages) { $1 }.merging(controlMessages) { $1 }

    private static let fileMessages: [String: PeerMessage.Content] = [
        "list_files_top": .listFiles(.init(id: 1, path: "", page: .init(limit: 100))),
        "list_files": .listFiles(.init(id: 2, path: "DCIM/Camera", page: .init(limit: 100, cursor: "fIMG_1.jpg"))),
        "files": .files(.init(id: 2, page: .init(items: [folder, photo], next: "fIMG_2.jpg", total: 240))),
        "files_empty_file": .files(.init(id: 3, page: .init(items: [
            .init(name: "empty", kind: .file, modified: 0, size: 0), .init(name: "none", kind: .folder, modified: 0, items: 0),
        ], total: 2))),
        "files_none": .files(.init(id: 3, page: .init(items: [], total: 0))),
        "files_failed_no_access": .filesFailed(.init(id: 4, reason: .noAccess)),
        "files_failed_not_found": .filesFailed(.init(id: 5, reason: .notFound)),
        "files_failed_unreadable": .filesFailed(.init(id: 6, reason: .unreadable)),
        "download_file": .downloadFile(.init(id: 7, path: "DCIM/IMG_2.jpg", offset: 4_000_000_000)),
        "download_file_urgent": .downloadFile(.init(id: 9, path: "DCIM/IMG_2.jpg", offset: 4, urgent: true)),
        "file_start": .fileStart(.init(id: 7, size: 5_000_000_000, modified: 1_798_000_001)),
        "file_data": .fileData(.init(id: 0x01020305, content: Data("hello".utf8))),
        "file_end": .fileEnd(.init(id: 7)),
        "download_failed_no_access": .downloadFailed(.init(id: 8, reason: .noAccess)),
        "download_failed_not_found": .downloadFailed(.init(id: 8, reason: .notFound)),
        "download_failed_unreadable": .downloadFailed(.init(id: 8, reason: .unreadable)),
        "download_failed_changed": .downloadFailed(.init(id: 8, reason: .changed)),
        "cancel_download": .cancelDownload(.init(id: 7)),
    ]

    private static let notificationMessages: [String: PeerMessage.Content] = [
        "notification_sync": .notificationSync(.init(access: true, ids: [chatId, mailId])),
        "notification_sync_no_access": .notificationSync(.init(access: false, ids: [])),
        "notification_posted_chat": .notificationPosted(chat),
        "notification_posted_mail": .notificationPosted(mail),
        "notifications_removed": .notificationsRemoved(.init(ids: [chatId])),
        "dismiss_notifications": .dismissNotifications(.init(request: 1, ids: [chatId])),
        "press_notification_reply": .pressNotification(.init(request: 2, id: chatId, revision: "0123456789abcdef", action: 0, text: "On my way")),
        "press_notification_button": .pressNotification(.init(request: 3, id: chatId, revision: "0123456789abcdef", action: 2, text: nil)),
        "snooze_notification": .snoozeNotification(.init(request: 4, id: chatId, minutes: 60)),
        "notification_result": .notificationResult(.init(request: 1)),
        "notification_result_no_access": .notificationResult(.init(request: 1, failure: .noAccess)),
        "notification_result_gone": .notificationResult(.init(request: 1, failure: .gone)),
        "notification_result_changed": .notificationResult(.init(request: 1, failure: .changed)),
        "notification_result_locked": .notificationResult(.init(request: 1, failure: .locked)),
        "notification_result_failed": .notificationResult(.init(request: 1, failure: .failed)),
        "load_image": .loadImage(.init(id: icon)),
        "image": .image(.init(id: icon, png: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))),
        "image_gone": .image(.init(id: icon, png: nil)),
    ]

    private static let photoMessages: [String: PeerMessage.Content] = [
        "list_photos": .listPhotos(.init(id: 10, page: .init(limit: 200))),
        "list_photos_album": .listPhotos(.init(id: 12, page: .init(limit: 200), album: "DCIM/Trips")),
        "photos": .photos(.init(id: 10, page: .init(items: [
            .init(id: "42", path: "DCIM/Camera/IMG_2.jpg", taken: 1_798_000_001, size: 5_000_000, type: "image/jpeg", width: 3000, height: 4000),
            smallPhoto,
        ], next: "1798000000:7", total: 240))),
        "load_thumbnail": .loadThumbnail(.init(id: 11, photo: "42")),
        "thumbnail": .thumbnail(.init(id: 0x01020305, jpeg: Data("hello".utf8))),
        "thumbnail_none": .thumbnail(.init(id: 1, jpeg: Data())),
        "list_albums": .listAlbums(.init(id: 13, page: .init(limit: 200, cursor: "/camera"))),
        "albums": .albums(.init(id: 13, page: .init(items: [
            .init(id: "/recents", name: "Recents", kind: .recents, count: 1204, cover: smallPhoto),
            .init(id: "/camera", name: "Camera", kind: .camera, count: 1, cover: smallPhoto),
            .init(id: "/favorites", name: "Favorites", kind: .favorites, count: 0),
            .init(id: "/screenshots", name: "Screenshots", kind: .screenshots, count: 0),
            .init(id: "DCIM/Trips", name: "Trips", kind: .folder, count: 0),
        ], next: "DCIM/Trips", total: 9))),
    ]

    private static let textMessages: [String: PeerMessage.Content] = [
        "list_conversations": .listConversations(.init(id: 14, page: .init(limit: 100))),
        "list_conversations_query": .listConversations(.init(id: 15, page: .init(limit: 100, cursor: "1798100000000:3"), query: "maya")),
        "conversations": .conversations(.init(id: 15, page: .init(items: [
            .init(
                id: "3", recipients: [.init(number: "+15550100", name: "Maya")],
                text: .init(id: "42", text: "See you at 7? 👩‍💻", time: 1_798_100_000, mine: false), unread: 2, canReply: true
            ),
            .init(id: "9", recipients: [.init(number: "AD-MYBANK")], text: .init(id: "7", text: "Hi", time: 1_798_000_000, mine: true, state: .failed), unread: 0, canReply: false),
        ], next: "1798000000000:9", total: 12))),
        "list_texts": .listTexts(.init(id: 16, conversation: "3", page: .init(limit: 100))),
        "texts": .texts(.init(id: 16, page: .init(items: [.init(id: "43", text: "Yes", time: 1_798_100_001, mine: true, state: .sending)], total: 1))),
        "list_contacts": .listContacts(.init(id: 17, page: .init(limit: 50), query: "ma")),
        "contacts": .contacts(.init(id: 17, page: .init(items: [
            .init(name: "Maya", number: "+1 555-0100", type: "Mobile"), .init(name: "Max", number: "5550101"),
        ], total: 2))),
        "send_text": .sendText(.init(request: 5, to: "+15550100", text: "On my way")),
        "text_result": .textResult(.init(request: 5, conversation: "3")),
        "text_result_no_access": .textResult(.init(request: 5, failure: .noAccess)),
        "text_result_no_service": .textResult(.init(request: 5, failure: .noService)),
        "text_result_failed": .textResult(.init(request: 5, failure: .failed)),
        "text_result_unconfirmed": .textResult(.init(request: 5, failure: .unconfirmed)),
        "texts_changed": .textsChanged(.init(access: true)),
        "mark_read": .markRead(.init(conversation: "3", text: "42")),
        "call_state_no_access": .callState(.init(access: false)),
        "call_state": .callState(callState),
        "list_calls": .listCalls(.init(id: 18, page: .init(limit: 100, cursor: nil))),
        "list_calls_missed": .listCalls(.init(id: 19, page: .init(limit: 100, cursor: "1798100000000:3"), query: "maya", missed: true)),
        "calls": .calls(.init(id: 18, page: .init(items: [
            .init(id: "42", number: "+15550100", name: "Maya", kind: .incoming, time: 1_798_100_000, seconds: 75),
            .init(id: "41", kind: .missed, time: 1_798_000_000),
        ], next: "1798000000000:41", total: 12))),
        "place_call": .placeCall(.init(request: 6, to: "+15550100")),
        "control_call": .controlCall(.init(request: 7, call: "c2", action: .decline)),
        "change_call_audio_mute": .changeCallAudio(.init(request: 8, muted: false)),
        "change_call_audio_device": .changeCallAudio(.init(request: 9, device: "b1")),
        "call_result": .callResult(.init(request: 7)),
        "call_result_no_access": .callResult(.init(request: 7, failure: .noAccess)),
        "call_result_gone": .callResult(.init(request: 7, failure: .gone)),
        "call_result_failed": .callResult(.init(request: 7, failure: .failed)),
        "clipboard_state": .clipboardState(.init(access: true)),
        "clipboard_state_no_access": .clipboardState(.init(access: false)),
        "clipboard_text": .clipboardText(.init(id: 1_798_100_000_123, text: "Hé 👩‍💻\n\thttps://example.com/?q=1&b=ü", seconds: 2)),
        "clipboard_text_too_long": .clipboardText(.init(id: 1_798_100_000_456, text: "", tooLong: true)),
        "watch_computer": .watchComputer(.init()),
        "watch_computer_live": .watchComputer(.with { $0.live = true }),
        "computer_state": .computerState(.with {
            ($0.access, $0.sharesFiles, $0.battery) = (true, true, .init(level: 82, state: .charging, source: .ac))
            ($0.storageSize, $0.storageFree) = (994_662_584_320, 412_316_860_416)
            ($0.memorySize, $0.memoryUsed) = (38_654_705_664, 21_474_836_480)
            ($0.processorLoad, $0.uptime) = (0, 356_400)
            ($0.processor, $0.product) = ("Apple M4 Pro", "MacBook Pro (14-inch, 2024)")
        }),
        "computer_state_no_battery": .computerState(.with { ($0.access, $0.storageSize, $0.memorySize, $0.processorLoad) = (true, 1000, 2000, 100) }),
        "computer_state_no_access": .computerState(.with { $0.sharesFiles = true }),
        "offer_ready": .offerReady(.init()),
        "offer_files": .offerFiles(.init(id: offerId, files: 3, size: 5_000_000_000, title: "Trip 👩‍💻")),
        "download_file_offered": .downloadFile(.init(id: 21, offer: offerId, number: 2, offset: 65_536)),
        "file_start_offered": .fileStart(.with {
            ($0.id, $0.size, $0.modified) = (21, 5_000_000_000, 1_798_000_001)
            ($0.path, $0.type) = ("Trip/IMG_2.jpg", "image/jpeg")
        }),
        "offer_ended_complete": .offerEnded(.init(id: offerId, reason: .complete, skipped: 1)),
        "offer_ended_declined": .offerEnded(.init(id: offerId, reason: .declined)),
        "offer_ended_stopped": .offerEnded(.init(id: offerId, reason: .stopped)),
        "offer_ended_no_space": .offerEnded(.init(id: offerId, reason: .noSpace)),
        "offer_ended_failed": .offerEnded(.init(id: offerId, reason: .failed)),
        "withdraw_offer": .withdrawOffer(.init(id: offerId)),
    ]

    nonisolated static let screen: MirrorVideo = {
        var video = plainScreen
        (video.width, video.height, video.cornerRadius) = (864, 1920, 80)
        var camera = MirrorVideo.Cutout()
        (camera.left, camera.top, camera.width, camera.height) = (400, 24, 64, 64)
        video.cutouts = [camera]
        return video
    }()
    nonisolated static let plainScreen: MirrorVideo = {
        var video = MirrorVideo()
        (video.id, video.width, video.height) = (6, 1920, 1080)
        video.parameters = Data([0, 0, 0, 1, 0x67, 0x42, 0, 0, 0, 1, 0x68, 0xCE])
        return video
    }()

    nonisolated static func frame(_ number: Int32, _ content: Data = Data("hello".utf8), key: Bool = false, more: Bool = false, id: Int32 = 6) -> PeerMessage.Content {
        var frame = MirrorFrame()
        (frame.id, frame.number, frame.key, frame.content, frame.more) = (id, number, key, content, more)
        return .mirrorFrame(frame)
    }

    nonisolated static func ended(_ reason: MirrorEnded.Reason, id: Int32 = 6) -> PeerMessage.Content {
        var ended = MirrorEnded()
        (ended.id, ended.reason) = (id, reason)
        return .mirrorEnded(ended)
    }

    private static let mirrorMessages: [String: PeerMessage.Content] = [
        "mirror_ready": .mirrorReady(.init()),
        "start_mirror": .startMirror(.init(id: 6)),
        "stop_mirror": .stopMirror(.init(id: 6)),
        "mirror_video": .mirrorVideo(screen),
        "mirror_video_plain": .mirrorVideo(plainScreen),
        "mirror_frame_part": frame(1, key: true, more: true),
        "mirror_frame": frame(2),
        "mirror_frame_received": .mirrorFrameReceived(.init(id: 6, number: 2, needsKey: false)),
        "mirror_frame_received_needs_key": .mirrorFrameReceived(.init(id: 6, number: 2, needsKey: true)),
        "mirror_ended_declined": ended(.declined),
        "mirror_ended_no_answer": ended(.noAnswer),
        "mirror_ended_cannot_ask": ended(.cannotAsk),
        "mirror_ended_busy": ended(.busy),
        "mirror_ended_stopped": ended(.stopped),
        "mirror_ended_failed": ended(.failed),
    ]

    private static func touch(_ phase: TouchScreen.Phase, _ x: Double, _ y: Double, _ time: TimeInterval) -> PeerMessage.Content {
        ControlInput.touch(phase, at: CGPoint(x: x, y: y), in: CGSize(width: 864, height: 1920), time: time).messages(for: 6)[0]
    }

    private static let controlMessages: [String: PeerMessage.Content] = [
        "control_state": control(true),
        "control_state_no_access": control(false),
        "touch_screen_down": touch(.down, 400.9, 1000, 81234.567),
        "touch_screen_move": touch(.move, 900, -3, 81234.583),
        "touch_screen_up": touch(.up, -1, 0, 81234.6),
        "press_key_back": ControlInput.key(.back).messages(for: 6)[0],
        "press_key_power_menu": ControlInput.key(.powerMenu).messages(for: 6)[0],
        "press_key_down": ControlInput.key(.down).messages(for: 6)[0],
        "type_text": ControlInput.text("Hé 👩‍💻\r\n").messages(for: 6)[0],
    ]

    nonisolated static func control(_ access: Bool) -> PeerMessage.Content {
        var state = ControlState()
        state.access = access
        return .controlState(state)
    }

    /// The name of each vector, and its bytes.
    private static let vectors: [(name: String, bytes: Data)] = PeerMessageVectors.hex.split(separator: "\n").map { line in
        let parts = line.split(separator: " ")
        return (String(parts[0]), bytes(String(parts[1])))
    }

    static func bytes(_ hex: String) -> Data {
        let digits = Array(hex)
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! })
    }

    @Test func everyVectorHasAMessage() {
        #expect(Self.vectors.map(\.name).sorted() == Self.messages.keys.sorted())
        // One for each field of the message, so none is forgotten.
        #expect(Set(Self.vectors.map { $0.bytes.prefix(2) }).count == 73)
    }

    @Test(arguments: vectors)
    func matchesTheContract(name: String, bytes: Data) throws {
        let message = try #require(Self.messages[name])
        #expect(try message.encoded() == bytes)
        #expect(try PeerMessage.Content(decoding: bytes) == message)
        #expect(try PeerMessage.Content(decoding: (Data([9]) + bytes).dropFirst()) == message, "a slice")
    }

    /// What the phone sends is valid here, not only readable.
    @Test func theVectorsOfAPhoneAreValid() {
        for case let message? in Self.messages.values {
            switch message {
            case .battery(let status): #expect(status.isValid)
            case .screenTime(let screenTime): #expect(screenTime.isValid)
            case .files(let list): #expect(list.isValid)
            case .notificationSync(let sync): #expect(sync.isValid)
            case .notificationPosted(let notification): #expect(notification.isValid)
            case .image(let image): #expect(image.isValid)
            case .photos(let list): #expect(list.isValid)
            case .albums(let list): #expect(list.isValid)
            case .conversations(let list): #expect(list.isValid)
            case .texts(let list): #expect(list.isValid)
            case .contacts(let list): #expect(list.isValid)
            case .mirrorVideo(let video): #expect(video.isValid)
            case .callState(let state): #expect(state.isValid)
            case .calls(let list): #expect(list.isValid)
            case .clipboardText(let text): #expect(text.isValid)
            default: break
            }
        }
    }

    /// The largest part of a file still fits in one frame.
    @Test func theLargestPartFitsInAFrame() throws {
        let part = Data(count: 65_500)
        for message in [PeerMessage.Content.fileData(.init(id: .max, content: part)), .thumbnail(.init(id: .max, jpeg: part)), Self.frame(.max, Data(count: MirrorFrame.maxPart), key: true, more: true, id: .max)] {
            // Noise adds 16 bytes.
            #expect(try message.encoded().count + 16 <= 65_535)
        }
    }

    // MARK: - From a newer phone

    @Test func ignoresUnknownFields() throws {
        // `reason: 2`, then a field 15 that this version doesn't have.
        guard case .pairReject(let reject) = try PeerMessage.Content(decoding: Self.bytes("320408027801")) else { return #expect(Bool(false)) }
        #expect(reject.reason == .expired)
    }

    /// The number of a value that this version doesn't have reads as `UNRECOGNIZED`.
    @Test func readsUnknownFailures() throws {
        guard case .filesFailed(let files) = try PeerMessage.Content(decoding: Self.bytes("ca010408011063")),
              case .downloadFailed(let file) = try PeerMessage.Content(decoding: Self.bytes("f2010408011063")),
              case .notificationResult(let notification) = try PeerMessage.Content(decoding: Self.bytes("b2020408011063")),
              case .textResult(let text) = try PeerMessage.Content(decoding: Self.bytes("b2030408011863"))
        else { return #expect(Bool(false)) }
        #expect(files.reason == .UNRECOGNIZED(99) && FileListError(files.reason) == .unreadable)
        #expect(file.reason == .UNRECOGNIZED(99) && FileTransferError(file.reason) == .unreadable)
        #expect(notification.hasFailure && NotificationActionError(notification.failure) == .failed)
        #expect(text.hasFailure && TextSendError(text.failure) == .refused)
        #expect(MirrorEnd(.UNRECOGNIZED(99)) == .failed && MirrorEnd(.unspecified) == .failed)
        #expect(OfferEnd(.init(id: 1, reason: .UNRECOGNIZED(99))) == .failed && OfferEnd(.init()) == .failed)
    }

    /// A failure without a reason is still a failure.
    @Test func readsFailuresWithoutAReason() {
        #expect(FileListError(.unspecified) == .unreadable && FileTransferError(.unspecified) == .unreadable)
        #expect(NotificationActionError(.unspecified) == .failed && TextSendError(.unspecified) == .refused)
        #expect(CallError(.unspecified) == .failed && CallError(.UNRECOGNIZED(99)) == .failed)
    }

    @Test(arguments: [
        "", // empty
        "7a00", "a20600", // fields 15 and 100, which don't exist
        "0a", "0a05", "0a0208", // cut off
        "0801", // `pair_request` as a number
        "820103" + "0a01ff", // a name that is not UTF-8
        "01", "11", "13", "06" + "7b7d", // messages of an older app: a type byte and JSON
        "107b226964223a2270686f6e652d31227d", "177b226964223a317d", "1c0102030568656c6c6f",
    ])
    func refusesMalformedMessages(hex: String) {
        #expect(throws: SecureChannelError.unexpectedMessage) { try PeerMessage.Content(decoding: Self.bytes(hex)) }
    }

    @Test(arguments: ["", "not-a-uuid", "6F1E2D3C-4B5A-4978-8A6B-5C4D3E2F1A0B", "6f1e2d3c4b5a49788a6b5c4d3e2f1a0b"])
    func refusesASessionIdInAnotherForm(id: String) {
        var request = PairRequest(sessionId: Self.sessionId, device: Self.phone)
        #expect(request.session == Self.sessionId)
        request.sessionID = id
        #expect(request.session == nil)
    }

    // MARK: - Missing fields

    /// Protocol Buffers read a missing field as 0, "" or `.unspecified`. What
    /// can't be right must be refused.
    @Test func refusesMissingFields() {
        #expect(!FileEntry(name: "a", kind: .unspecified, modified: 1).isValid && !FileEntry(name: "a", kind: .UNRECOGNIZED(9), modified: 1).isValid)
        #expect(!Photo().isValid && !PhotoAlbum().isValid && !Conversation().isValid && !TextMessage().isValid && !PhoneContact().isValid)
        #expect(!PhoneNotification().isValid && !NotificationImage().isValid && !ScreenTime(access: true, days: [.init()]).isValid)
        #expect(!PhoneCall().isValid && !CallRecord().isValid && !CallAudio(muted: false, devices: [.init()]).isValid && !PlaceCall().isValid)
        #expect(!PairRequest().hasDevice && PairRequest().session == nil && !SendTextRequest().isValid)

        var notification = Self.chat
        notification.clearApp()
        #expect(!notification.isValid)
        var conversation = Conversation(id: "3", recipients: [.init(number: "1")], text: .init(id: "1", text: "", time: 0, mine: false), unread: 0, canReply: true)
        #expect(conversation.isValid)
        conversation.clearText()
        #expect(!conversation.isValid)
        #expect(LinkedDevice.Kind(DeviceDescription.Kind.unspecified) == nil && LinkedDevice.Kind(DeviceDescription.Kind.UNRECOGNIZED(9)) == nil)
        #expect(LinkedDevice.Kind(DeviceDescription.Kind.computer) == nil && LinkedDevice.Kind(DeviceDescription.Kind.tablet) == .tablet)
    }
}
