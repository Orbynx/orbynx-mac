import Foundation

extension IncomingFiles {
    /// Such as "IMG_1.jpg" or "IMG_1.jpg and 3 more".
    var title: String { count == 1 ? firstName : "\(firstName) and \((count - 1).formatted()) more" }

    /// The title of a banner.
    var headline: String {
        switch state {
        case .waiting, .loading: "Receiving \(title)"
        case .finished: "Received \(title)"
        case .stopped, .failed: count == 1 ? "\(firstName) didn't arrive" : "Files didn't arrive"
        }
    }

    var statusText: String {
        switch state {
        case .waiting: "Waiting for \(deviceName) · \(amountText)"
        case .loading: [amountText, secondsLeft.map(Download.timeText)].compactMap(\.self).joined(separator: " · ")
        case .finished(0): "From \(deviceName) · \(received.fileSizeText)"
        case .finished(let skipped):
            "From \(deviceName) · \(received.fileSizeText) · \(skipped == 1 ? "1 file" : "\(skipped.formatted()) files") couldn't be read"
        case .stopped: "Stopped"
        case .failed(let failure):
            switch failure {
            case .withdrawn: "Stopped on \(deviceName)"
            case .noSpace: "This Mac has no space left"
            case .notSaved(let reason): reason
            case .unreadable: "\(deviceName) couldn't read \(count == 1 ? "it" : "them")"
            case .timedOut: "\(deviceName) stopped sending"
            }
        }
    }

    private var amountText: String { "\(received.fileSizeText) of \(total.fileSizeText)" }
}
