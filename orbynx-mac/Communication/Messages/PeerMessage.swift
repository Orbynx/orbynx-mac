import Foundation

/// A message inside a `SecureChannel`: type (1 byte) || JSON body, empty for
/// many types. Only `fileData` and `thumbnail` have bytes instead. Shared
/// contract with Android.
///
/// The `pair` messages link two devices. The others belong to a session with a
/// linked device. Each is refused in the other place.
nonisolated enum PeerMessage: Equatable, Sendable {
    nonisolated enum RejectReason: String, Codable, Sendable {
        /// A user said no, or left the pairing screen.
        case declined
        /// The session ran out. The Mac's clock decides.
        case expired
        /// Anything else, such as a changed identity.
        case refused
    }

    case pairRequest(sessionId: UUID, device: DeviceDescription) // 0x01 phone → Mac
    case pairDetails(DeviceDescription)                          // 0x02 Mac → phone
    case pairConfirm                                             // 0x03 phone → Mac: codes match
    case pairAccept                                              // 0x04 Mac → phone: codes match
    case pairStored                                              // 0x05 phone → Mac: saved
    case pairReject(RejectReason)                                // 0x06 either way

    case hello(DeviceDescription)                                // 0x10 both ways: opens a session
    case ping                                                    // 0x11 Mac → phone
    case pong                                                    // 0x12 phone → Mac
    case notLinked                                               // 0x13 either way: not trusted, or no longer

    /// Mac → phone: send the current value of each topic now, and again whenever
    /// it changes. Replaces the last subscription. Unknown topics are ignored.
    case subscribe([String])                                     // 0x14
    case battery(BatteryStatus)                                  // 0x15 phone → Mac, if subscribed
    case screenTime(ScreenTime)                                  // 0x16 phone → Mac, if subscribed

    /// Mac → phone: one page of a folder. The phone answers each with `files`
    /// or `filesFailed`.
    case listFiles(FileListRequest)                              // 0x17
    case files(FileList)                                         // 0x18 phone → Mac
    case filesFailed(FileListFailure)                            // 0x19 phone → Mac

    /// Mac → phone: send a file. The phone answers with `fileStart`, `fileData`
    /// until the file is complete, and `fileEnd`, or at any point with
    /// `downloadFailed`.
    case downloadFile(FileDownloadRequest)                       // 0x1A
    case fileStart(FileStart)                                    // 0x1B phone → Mac
    case fileData(FileData)                                      // 0x1C phone → Mac
    case fileEnd(id: Int)                                        // 0x1D phone → Mac: every byte was sent
    case downloadFailed(FileDownloadFailure)                     // 0x1E phone → Mac
    /// Mac → phone: stop sending a file. Without an answer.
    case cancelDownload(id: Int)                                 // 0x1F

    /// phone → Mac, if subscribed: which notifications exist now. One
    /// `notificationPosted` for each follows.
    case notificationSync(NotificationSync)                      // 0x20
    case notificationPosted(PhoneNotification)                   // 0x21 phone → Mac: new or changed
    case notificationsRemoved([String])                          // 0x22 phone → Mac

    /// Mac → phone. The phone answers each with `notificationResult`. Only
    /// after `notificationSync`: an older phone doesn't know them, and would
    /// close the session.
    case clearNotifications(ClearNotifications)                  // 0x23
    case pressNotification(PressNotification)                    // 0x24
    case snoozeNotification(SnoozeNotification)                  // 0x25
    case notificationResult(NotificationResult)                  // 0x26 phone → Mac

    /// Mac → phone. The phone answers each with `image`.
    case loadImage(id: String)                                   // 0x27
    case image(NotificationImage)                                // 0x28 phone → Mac

    /// Mac → phone: one page of an album, or of all photos. The phone answers
    /// each with `photos` or `filesFailed`.
    case listPhotos(PhotoListRequest)                            // 0x29
    case photos(PhotoList)                                       // 0x2A phone → Mac
    /// Mac → phone. The phone answers each with `thumbnail`, in any order.
    case loadThumbnail(ThumbnailRequest)                         // 0x2B
    case thumbnail(Thumbnail)                                    // 0x2C phone → Mac
    /// Mac → phone: one page of the albums. The phone answers each with
    /// `albums` or `filesFailed`.
    case listAlbums(AlbumListRequest)                            // 0x2D
    case albums(AlbumList)                                       // 0x2E phone → Mac

    /// Mac → phone: one page of the conversations, of one conversation, or of
    /// the contacts. The phone answers each with the message after it, or with
    /// `filesFailed`. Only after `textsChanged`: an older phone doesn't know
    /// them, and would close the session.
    case listConversations(ConversationListRequest)              // 0x2F
    case conversations(ConversationList)                         // 0x30 phone → Mac
    case listTexts(TextListRequest)                              // 0x31
    case texts(TextList)                                         // 0x32 phone → Mac
    case listContacts(ContactListRequest)                        // 0x33
    case contacts(ContactList)                                   // 0x34 phone → Mac
    /// Mac → phone: send an SMS. The phone answers each with `textResult`.
    case sendText(SendTextRequest)                               // 0x35
    case textResult(SendTextResult)                              // 0x36 phone → Mac
    /// phone → Mac, if subscribed: at once, and after every change.
    case textsChanged(TextsChange)                               // 0x37
    /// Mac → phone, without an answer.
    case markRead(MarkReadRequest)                               // 0x38

    private struct PairRequestBody: Codable { let sid: String; let device: DeviceDescription }
    private struct PairRejectBody: Codable { let reason: String }
    private struct SubscribeBody: Codable { let topics: [String] }
    private struct FileIdBody: Codable { let id: Int }
    private struct NotificationIdsBody: Codable { let ids: [String] }
    private struct ImageIdBody: Codable { let id: String }

    func encoded() throws -> Data {
        let json = JSONEncoder()
        return switch self {
        case .pairRequest(let id, let device):
            try [0x01] + json.encode(PairRequestBody(sid: id.uuidString.lowercased(), device: device))
        case .pairDetails(let device): try [0x02] + json.encode(device)
        case .pairConfirm: Data([0x03])
        case .pairAccept: Data([0x04])
        case .pairStored: Data([0x05])
        case .pairReject(let reason): try [0x06] + json.encode(PairRejectBody(reason: reason.rawValue))
        case .hello(let device): try [0x10] + json.encode(device)
        case .ping: Data([0x11])
        case .pong: Data([0x12])
        case .notLinked: Data([0x13])
        case .subscribe(let topics): try [0x14] + json.encode(SubscribeBody(topics: topics))
        case .battery(let status): try [0x15] + json.encode(status)
        case .screenTime(let screenTime): try [0x16] + json.encode(screenTime)
        case .listFiles(let request): try [0x17] + json.encode(request)
        case .files(let list): try [0x18] + json.encode(list)
        case .filesFailed(let failure): try [0x19] + json.encode(failure)
        case .downloadFile(let request): try [0x1A] + json.encode(request)
        case .fileStart(let start): try [0x1B] + json.encode(start)
        case .fileData(let data): Self.bytes(0x1C, data.id, data.bytes)
        case .fileEnd(let id): try [0x1D] + json.encode(FileIdBody(id: id))
        case .downloadFailed(let failure): try [0x1E] + json.encode(failure)
        case .cancelDownload(let id): try [0x1F] + json.encode(FileIdBody(id: id))
        case .notificationSync(let sync): try [0x20] + json.encode(sync)
        case .notificationPosted(let notification): try [0x21] + json.encode(notification)
        case .notificationsRemoved(let ids): try [0x22] + json.encode(NotificationIdsBody(ids: ids))
        case .clearNotifications(let command): try [0x23] + json.encode(command)
        case .pressNotification(let command): try [0x24] + json.encode(command)
        case .snoozeNotification(let command): try [0x25] + json.encode(command)
        case .notificationResult(let result): try [0x26] + json.encode(result)
        case .loadImage(let id): try [0x27] + json.encode(ImageIdBody(id: id))
        case .image(let image): try [0x28] + json.encode(image)
        case .listPhotos(let request): try [0x29] + json.encode(request)
        case .photos(let list): try [0x2A] + json.encode(list)
        case .loadThumbnail(let request): try [0x2B] + json.encode(request)
        case .thumbnail(let thumbnail): Self.bytes(0x2C, thumbnail.id, thumbnail.jpeg)
        case .listAlbums(let request): try [0x2D] + json.encode(request)
        case .albums(let list): try [0x2E] + json.encode(list)
        case .listConversations(let request): try [0x2F] + json.encode(request)
        case .conversations(let list): try [0x30] + json.encode(list)
        case .listTexts(let request): try [0x31] + json.encode(request)
        case .texts(let list): try [0x32] + json.encode(list)
        case .listContacts(let request): try [0x33] + json.encode(request)
        case .contacts(let list): try [0x34] + json.encode(list)
        case .sendText(let request): try [0x35] + json.encode(request)
        case .textResult(let result): try [0x36] + json.encode(result)
        case .textsChanged(let change): try [0x37] + json.encode(change)
        case .markRead(let request): try [0x38] + json.encode(request)
        }
    }

    private static func bytes(_ type: UInt8, _ id: Int, _ content: Data) -> Data {
        Data([type]) + withUnsafeBytes(of: UInt32(truncatingIfNeeded: id).bigEndian) { Data($0) } + content
    }

    /// The id at the start of a body without JSON.
    private static func id(in body: Data) -> Int { body.prefix(4).reduce(0) { $0 << 8 | Int($1) } }

    /// - Throws: `unexpectedMessage` for an unknown type or a malformed body.
    init(decoding data: Data) throws(SecureChannelError) {
        let json = JSONDecoder()
        let body = data.dropFirst()
        do {
            switch data.first {
            case 0x01:
                let request = try json.decode(PairRequestBody.self, from: body)
                // Lowercase only, as in the QR code.
                guard let id = UUID(uuidString: request.sid), id.uuidString.lowercased() == request.sid else { throw SecureChannelError.unexpectedMessage }
                self = .pairRequest(sessionId: id, device: request.device)
            case 0x02: self = .pairDetails(try json.decode(DeviceDescription.self, from: body))
            case 0x03: self = .pairConfirm
            case 0x04: self = .pairAccept
            case 0x05: self = .pairStored
            case 0x06:
                let reason = try json.decode(PairRejectBody.self, from: body).reason
                self = .pairReject(RejectReason(rawValue: reason) ?? .refused)
            case 0x10: self = .hello(try json.decode(DeviceDescription.self, from: body))
            case 0x11: self = .ping
            case 0x12: self = .pong
            case 0x13: self = .notLinked
            case 0x14: self = .subscribe(try json.decode(SubscribeBody.self, from: body).topics)
            case 0x15: self = .battery(try json.decode(BatteryStatus.self, from: body))
            case 0x16: self = .screenTime(try json.decode(ScreenTime.self, from: body))
            case 0x17: self = .listFiles(try json.decode(FileListRequest.self, from: body))
            case 0x18: self = .files(try json.decode(FileList.self, from: body))
            case 0x19: self = .filesFailed(try json.decode(FileListFailure.self, from: body))
            case 0x1A: self = .downloadFile(try json.decode(FileDownloadRequest.self, from: body))
            case 0x1B: self = .fileStart(try json.decode(FileStart.self, from: body))
            case 0x1C:
                guard body.count > 4 else { throw SecureChannelError.unexpectedMessage }
                self = .fileData(.init(id: Self.id(in: body), bytes: body.dropFirst(4)))
            case 0x1D: self = .fileEnd(id: try json.decode(FileIdBody.self, from: body).id)
            case 0x1E: self = .downloadFailed(try json.decode(FileDownloadFailure.self, from: body))
            case 0x1F: self = .cancelDownload(id: try json.decode(FileIdBody.self, from: body).id)
            case 0x20: self = .notificationSync(try json.decode(NotificationSync.self, from: body))
            case 0x21: self = .notificationPosted(try json.decode(PhoneNotification.self, from: body))
            case 0x22: self = .notificationsRemoved(try json.decode(NotificationIdsBody.self, from: body).ids)
            case 0x23: self = .clearNotifications(try json.decode(ClearNotifications.self, from: body))
            case 0x24: self = .pressNotification(try json.decode(PressNotification.self, from: body))
            case 0x25: self = .snoozeNotification(try json.decode(SnoozeNotification.self, from: body))
            case 0x26: self = .notificationResult(try json.decode(NotificationResult.self, from: body))
            case 0x27: self = .loadImage(id: try json.decode(ImageIdBody.self, from: body).id)
            case 0x28: self = .image(try json.decode(NotificationImage.self, from: body))
            case 0x29: self = .listPhotos(try json.decode(PhotoListRequest.self, from: body))
            case 0x2A: self = .photos(try json.decode(PhotoList.self, from: body))
            case 0x2B: self = .loadThumbnail(try json.decode(ThumbnailRequest.self, from: body))
            case 0x2C:
                guard body.count >= 4 else { throw SecureChannelError.unexpectedMessage }
                self = .thumbnail(.init(id: Self.id(in: body), jpeg: body.dropFirst(4)))
            case 0x2D: self = .listAlbums(try json.decode(AlbumListRequest.self, from: body))
            case 0x2E: self = .albums(try json.decode(AlbumList.self, from: body))
            case 0x2F: self = .listConversations(try json.decode(ConversationListRequest.self, from: body))
            case 0x30: self = .conversations(try json.decode(ConversationList.self, from: body))
            case 0x31: self = .listTexts(try json.decode(TextListRequest.self, from: body))
            case 0x32: self = .texts(try json.decode(TextList.self, from: body))
            case 0x33: self = .listContacts(try json.decode(ContactListRequest.self, from: body))
            case 0x34: self = .contacts(try json.decode(ContactList.self, from: body))
            case 0x35: self = .sendText(try json.decode(SendTextRequest.self, from: body))
            case 0x36: self = .textResult(try json.decode(SendTextResult.self, from: body))
            case 0x37: self = .textsChanged(try json.decode(TextsChange.self, from: body))
            case 0x38: self = .markRead(try json.decode(MarkReadRequest.self, from: body))
            default: throw SecureChannelError.unexpectedMessage
            }
        } catch {
            throw .unexpectedMessage
        }
    }
}
