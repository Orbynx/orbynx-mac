import AppKit

/// Files that the user drags to the box or to the icon in the menu bar.
///
/// Apps such as Photos and Mail only promise a file, and write it once it is
/// dropped. Those go into a `TemporaryCopy`.
enum FileDrop {
    static let types: [NSPasteboard.PasteboardType] =
        [.fileURL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }

    static func hasFiles(_ pasteboard: NSPasteboard) -> Bool { pasteboard.availableType(from: types) != nil }

    /// - Returns: `false` if there is nothing to take.
    static func add(from pasteboard: NSPasteboard, to box: SendBox) -> Bool {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty {
            Task { await box.add(urls) }
            return true
        }
        let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver] ?? []
        guard !promises.isEmpty, let copy = try? TemporaryCopy() else { return false }
        for promise in promises {
            // Called for each file, once it is written.
            promise.receivePromisedFiles(atDestination: copy.folder, operationQueue: queue) { @Sendable [weak box] url, error in
                guard error == nil else { return }
                Task { @MainActor in await box?.add([url], copy: copy) }
            }
        }
        return true
    }

    /// The other app writes on it, so it is not the main one.
    private static let queue = OperationQueue()
}
