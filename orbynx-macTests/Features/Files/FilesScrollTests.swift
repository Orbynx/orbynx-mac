import AppKit
import OrbynxProtocol
import SwiftUI
import Testing
@testable import orbynx_mac

/// The Files page in a window that is never shown.
@Suite("FilesScroll", .timeLimit(.minutes(1)))
struct FilesScrollTests {
    private func scrollView(in view: NSView) -> NSScrollView? {
        // The last one is the page on top.
        view.subviews.reversed().lazy.compactMap { ($0 as? NSScrollView) ?? scrollView(in: $0) }.first
    }

    /// - Parameter delay: how long the phone takes. The longer one shows that the folder is loading.
    @Test(arguments: [Duration.zero, .milliseconds(80)])
    func goingBackOpensAFolderWhereItWasLeft(delay: Duration) async throws {
        let entries = (0..<100).map { FileEntry(name: "Folder \($0)", kind: .folder, modified: 1) }
        let browser = FileBrowser(patienceTime: .milliseconds(20)) { _, _ throws(FileListError) in
            try? await Task.sleep(for: delay)
            return Page(items: entries, next: nil, total: entries.count)
        }
        let device = LinkedDevice(
            id: "a", name: "Pixel", model: "Google Pixel", platform: "Android 16", kind: .phone, fingerprint: "ab",
            pairedAt: .now, lastConnectedAt: nil, status: .connected
        )
        let host = NSHostingView(rootView: FilesView(device: device, browser: browser, downloads: DownloadManager()))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 900, height: 600), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        /// SwiftUI can move it by a part of a point. That must not add up.
        func isAt(_ offset: CGFloat) -> Bool {
            host.layoutSubtreeIfNeeded()
            return scrollView(in: host).map { abs($0.contentView.bounds.minY - offset) < 1 } == true
        }

        try await eventually("the top is shown") { isAt(0) }
        let first = try #require(scrollView(in: host))
        first.contentView.scroll(to: .init(x: 0, y: 1234))
        first.reflectScrolledClipView(first.contentView)
        try await eventually("it is noted") { browser.scrollOffset(of: []) == 1234 }

        for _ in 1...4 {
            let before = scrollView(in: host)
            browser.open(entries[50])
            try await eventually("a new folder starts at the top") { browser.listing.path.count == 1 && scrollView(in: host) !== before && isAt(0) }
            browser.goBack(to: 0)
            try await eventually("back where it was") { isAt(1234) }
            try await Task.sleep(for: .milliseconds(300))
            #expect(isAt(1234), "and it stays there")
        }
        #expect(browser.scrollOffset(of: []) == 1234)
    }
}
