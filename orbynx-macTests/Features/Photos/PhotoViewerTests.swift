import AppKit
import OrbynxProtocol
import SwiftUI
import Testing
@testable import orbynx_mac

/// The keys of an open photo, as real key events in a window.
@Suite("PhotoViewer", .timeLimit(.minutes(1)))
final class PhotoViewerTests {
    @Observable final class Shown {
        var photo: Photo?
        var downloads = 0
    }

    private struct Page: View {
        let library: PhotoLibrary
        let shown: Shown
        var body: some View {
            if let photo = shown.photo {
                PhotoViewer(
                    photo: photo, library: library, isConnected: true, downloads: DownloadManager(), location: .shared,
                    onShow: { shown.photo = $0 }, onDownload: { shown.downloads += 1 }, onClose: { shown.photo = nil }
                )
                .frame(width: 800, height: 600)
            }
        }
    }

    private func press(_ code: UInt16, _ character: String, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code
        )!
        if flags.contains(.command) { _ = window.performKeyEquivalent(with: event) } else { window.sendEvent(event) }
    }

    @Test func arrowsMoveAndEscapeCloses() async throws {
        let photos = (1...3).reversed().map { Photo(id: "\($0)", path: "\($0).jpg", taken: Int64($0), size: 1) }
        let source = PhotoSource(
            albums: { _, _ in .init(items: [], total: 0) }, list: { _, _, _ in .init(items: photos, total: 3) }, thumbnail: { _, _ in nil },
            fetch: { _, _, _ throws(FileTransferError) in throw .notFound }
        )
        let library = PhotoLibrary(album: "DCIM", deviceId: "phone", source: source, pictures: .init(deviceId: "phone", source: source))
        library.connected()
        try await eventually("loaded") { library.photos.count == 3 }
        let shown = Shown()
        shown.photo = photos[0]
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Page(library: library, shown: shown))
        window.orderFrontRegardless()
        defer { window.close() }

        let right = { self.press(124, "\u{F703}", [.numericPad, .function], in: window) }
        try await eventually("the next one") {
            if shown.photo == photos[0] { right() }
            return shown.photo == photos[1]
        }
        try await Task.sleep(for: .milliseconds(50)) // The buttons follow the photo.
        press(123, "\u{F702}", [.numericPad, .function], in: window)
        try await eventually("back") { shown.photo == photos[0] }
        press(1, "s", .command, in: window)
        #expect(shown.downloads == 1)
        press(53, "\u{1B}", in: window)
        try await eventually("closed") { shown.photo == nil }
    }
}
