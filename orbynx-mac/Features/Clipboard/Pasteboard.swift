import AppKit

/// The clipboard of this Mac. Tests replace it.
protocol Pasteboard {
    /// Different after everything that any app copies.
    var changeCount: Int { get }
    func put(_ text: String)
}

/// It is only written, never read: macOS asks the user before an app may read it.
struct SystemPasteboard: Pasteboard {
    var changeCount: Int { NSPasteboard.general.changeCount }

    func put(_ text: String) {
        // Otherwise macOS would hand it to the user's other Apple devices, through iCloud.
        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
        NSPasteboard.general.setString(text, forType: .string)
    }
}
