import Foundation
import OrbynxProtocol

nonisolated extension FileOffer {
    /// The most files in one offer. A shared contract with Android.
    static let maxFiles = 100_000
    /// Of the title, in bytes.
    static let maxTitleLength = 255

    /// - Parameter title: cut if it is too long.
    init(id: Int64, files: Int, size: Int64, title: String) {
        self.init()
        (self.id, self.files, self.size) = (id, Int32(clamping: files), size)
        var title = Substring(title)
        while title.utf8.count > Self.maxTitleLength { title.removeLast() }
        self.title = String(title)
    }

    /// Whether an offer from a phone follows the contract.
    var isValid: Bool {
        id > 0 && (1...Int32(Self.maxFiles)).contains(files) && size >= 0 && (1...Self.maxTitleLength).contains(title.utf8.count)
    }

    /// Nobody can guess the next one, and it never is 0.
    static func randomId() -> Int64 { .random(in: 1 ... .max) }
}

nonisolated extension OfferEnded {
    init(id: Int64, reason: Reason, skipped: Int32 = 0) {
        self.init()
        (self.id, self.reason, self.skipped) = (id, reason, skipped)
    }
}

nonisolated extension WithdrawOffer {
    init(id: Int64) {
        self.init()
        self.id = id
    }
}

nonisolated extension FileDownloadRequest {
    /// For a file from an offer.
    init(id: Int32, offer: Int64, number: Int32, offset: Int64) {
        self.init(id: id, path: "", offset: offset)
        (offered.offer, offered.number) = (offer, number)
    }
}

nonisolated extension FileStart {
    /// The most bytes of the path of an offered file.
    static let maxPathLength = 4096

    /// Whether it names an offered file. The parts of the path can still be anything.
    var hasValidPath: Bool { (1...Self.maxPathLength).contains(path.utf8.count) }
}
