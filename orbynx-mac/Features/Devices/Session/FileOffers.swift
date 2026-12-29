import OrbynxProtocol
import Synchronization

/// Files that this Mac offers to a phone.
nonisolated struct OfferedFiles: Sendable {
    let offer: FileOffer
    /// Answers the request for one of them. Its number is valid.
    let read: FileLine.Read
}

/// The offer of files that is open in one session. The phone collects the
/// files, so this answers its requests, and hears from it when the offer is over.
nonisolated final class FileOffers: Sendable {
    private struct Open {
        let files: OfferedFiles
        let continuation: CheckedContinuation<OfferEnd, Never>
    }

    private let open = Mutex<Open?>(nil)
    private let line: FileLine
    private let outbox: Outbox

    init(outbox: Outbox) { (self.outbox, line) = (outbox, FileLine(outbox: outbox)) }

    /// Offers files. `continuation` is resumed when the offer is over, for any
    /// reason. The last one must be over.
    func start(_ files: OfferedFiles, _ continuation: CheckedContinuation<OfferEnd, Never>) {
        let previous = open.withLock { open in
            defer { open = Open(files: files, continuation: continuation) }
            return open
        }
        previous?.continuation.resume(returning: .withdrawn)
        outbox.yield(.offerFiles(files.offer))
    }

    /// Takes the offer back. Does nothing if it is over.
    func withdraw(_ id: Int64) {
        if finish(id, .withdrawn) { outbox.yield(.withdrawOffer(.init(id: id))) }
    }

    /// The session is over.
    func end() {
        if let id = open.withLock({ $0?.files.offer.id }) { finish(id, .disconnected) }
    }

    /// - Returns: `false` if the message is not about an offer.
    /// - Throws: `unexpectedMessage` if the phone breaks the contract. The session must end then.
    func handle(_ message: PeerMessage.Content) throws(SecureChannelError) -> Bool {
        switch message {
        case .downloadFile(let request) where request.hasOffered:
            guard request.offered.number > 0, request.offset >= 0 else { throw .unexpectedMessage }
            if let files = files(request.offered.offer), request.offered.number > files.offer.files { throw .unexpectedMessage }
            try line.add(request)
        case .cancelDownload(let request):
            // It can also be one of the shared files.
            return line.cancel(request.id)
        case .offerEnded(let ended):
            guard ended.skipped >= 0 else { throw .unexpectedMessage }
            finish(ended.id, OfferEnd(ended))
        default:
            return false
        }
        return true
    }

    /// Answers until cancelled.
    func run() async {
        await line.run { request, send in
            let id = request.offered.offer
            // It was withdrawn while the request was on its way.
            guard let files = self.files(id) else {
                _ = await send(.downloadFailed(.init(id: request.id, reason: .notFound)))
                return
            }
            await files.read(request) { message in
                guard self.files(id) != nil else { return false }
                return await send(message)
            }
        }
    }

    /// `nil` if this offer is over.
    private func files(_ id: Int64) -> OfferedFiles? {
        open.withLock { $0?.files.offer.id == id ? $0?.files : nil }
    }

    @discardableResult
    private func finish(_ id: Int64, _ end: OfferEnd) -> Bool {
        let over = open.withLock { open -> Open? in
            guard open?.files.offer.id == id else { return nil }
            defer { open = nil }
            return open
        }
        over?.continuation.resume(returning: end)
        return over != nil
    }
}
