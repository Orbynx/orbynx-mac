import Foundation

extension Download {
    /// What the list says below the name.
    var statusText: String {
        switch state {
        case .waiting: received > 0 ? "Waiting to continue · \(amountText)" : "Waiting for \(deviceName)…"
        case .preparing: "Looking through the folder…"
        case .loading:
            [amountText, speed.map { "\(Int64($0).fileSizeText)/s" }, secondsLeft.map(Self.timeText)].compactMap(\.self).joined(separator: " · ")
        case .paused: "Paused · \(amountText)"
        case .finished:
            [total?.fileSizeText, entry.isFolder ? filesText(filesDone) : nil, skipped > 0 ? "\(filesText(skipped)) couldn't be read" : nil]
                .compactMap(\.self).joined(separator: " · ")
        case .cancelled: "Cancelled"
        case .failed(let error): error.localizedDescription
        }
    }

    /// Such as "12 MB of 80 MB", and for a folder "3 of 40 files" too.
    private var amountText: String {
        let bytes = total.map { "\(received.fileSizeText) of \($0.fileSizeText)" } ?? received.fileSizeText
        return entry.isFolder && fileCount > 1 ? "\(filesDone.formatted()) of \(filesText(fileCount)) · \(bytes)" : bytes
    }

    private func filesText(_ count: Int) -> String { count == 1 ? "1 file" : "\(count.formatted()) files" }

    /// Such as "2 min left". Rounded up, so that it never says 0.
    static func timeText(_ seconds: Double) -> String {
        guard seconds < 360_000 else { return "a long time left" }
        let seconds = max(1, Int(seconds.rounded(.up)))
        if seconds < 60 { return "\(seconds) s left" }
        if seconds < 3600 { return "\((seconds + 59) / 60) min left" }
        return "\(seconds / 3600) h \(seconds % 3600 / 60) min left"
    }
}
