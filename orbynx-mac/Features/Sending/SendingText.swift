import Foundation

extension Sending {
    /// Such as "IMG_1.jpg" or "IMG_1.jpg and 3 more".
    var title: String { files.count == 1 ? files[0].name : "\(files[0].name) and \((files.count - 1).formatted()) more" }

    /// What the box says below the name of the phone.
    var statusText: String {
        switch state {
        case .waiting: sent > 0 ? "Waiting to continue · \(amountText)" : "Waiting for \(deviceName)…"
        case .preparing: "Looking through the files…"
        case .offered: "Asking \(deviceName)…"
        case .sending:
            [amountText, secondsLeft.map(Download.timeText)].compactMap(\.self).joined(separator: " · ")
        case .finished(let skipped):
            ["Sent", total?.fileSizeText, skipped > 0 ? "\(Self.filesText(skipped)) couldn't be read" : nil].compactMap(\.self).joined(separator: " · ")
        case .declined: "\(deviceName) declined"
        case .stopped: "Stopped on \(deviceName)"
        case .failed(let failure): failure.text(deviceName)
        }
    }

    /// Such as "12 MB of 80 MB". The size of the last parts is on its way.
    private var amountText: String {
        guard let total else { return sent.fileSizeText }
        return "\(sent.fileSizeText) of \(max(sent, total).fileSizeText)"
    }

    static func filesText(_ count: Int) -> String { count == 1 ? "1 file" : "\(count.formatted()) files" }
}

extension Sending.Failure {
    fileprivate func text(_ deviceName: String) -> String {
        switch self {
        case .empty: "There are no files in it"
        case .tooMany: "More than \(100_000.formatted()) files"
        case .noSpace: "\(deviceName) has no space left"
        case .phone: "\(deviceName) couldn't save it"
        case .connection: "The connection was lost"
        case .unreadable: "The files couldn't be read"
        }
    }
}

extension SendBox.Readiness {
    /// What to know about a device that gets nothing now.
    func text(for device: LinkedDevice) -> String {
        switch self {
        case .ready: "Ready"
        case .offline: device.status.title
        case .outdated: "Needs a newer Orbynx"
        }
    }
}

extension SendBox {
    /// Such as "3 items · 24 MB".
    var summary: String {
        let items = files.count == 1 ? "1 item" : "\(files.count.formatted()) items"
        return size > 0 ? "\(items) · \(size.fileSizeText)" : items
    }
}
