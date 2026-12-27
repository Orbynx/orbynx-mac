import Foundation

/// What the page says when the phone shows nothing.
nonisolated struct MirrorNotice: Equatable {
    let symbol: String
    let title: String
    let detail: String

    /// - Returns: `nil` for this Mac's own stop, which needs no words.
    init?(_ end: MirrorEnd, phone: String) {
        switch end {
        case .cancelled: return nil
        case .declined:
            self.init("hand.raised", "Not allowed", "\(phone) said no. Nothing was shown.")
        case .noAnswer:
            self.init("clock", "No answer", "Nobody answered the question on \(phone).")
        case .cannotAsk:
            self.init("bell.slash", "\(phone) can't ask", "Open Orbynx on the phone, or allow its notifications there.")
        case .busy:
            self.init("rectangle.on.rectangle", "Already mirroring", "\(phone) shows its screen on another Mac.")
        case .stopped:
            self.init("stop.circle", "Stopped on the phone", "Mirroring was ended there, or the phone was locked.")
        case .failed:
            self.init("exclamationmark.triangle", "The phone couldn't record", "Unlock \(phone) and try again.")
        case .unreadable:
            self.init("exclamationmark.triangle", "The video can't be shown", "This Mac couldn't read what \(phone) sent.")
        case .offline, .disconnected:
            self.init("wifi.slash", "The connection was lost", "Start again once \(phone) is connected.")
        }
    }

    private init(_ symbol: String, _ title: String, _ detail: String) { (self.symbol, self.title, self.detail) = (symbol, title, detail) }
}
