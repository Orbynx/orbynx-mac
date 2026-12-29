import AppKit
import UniformTypeIdentifiers

/// "Orbynx" in the Share menu of other apps. It has no window of its own: it
/// hands the files to Orbynx, which shows them in its send box.
///
/// macOS starts it as a process of its own, with access to the shared files
/// only. Opening them in Orbynx passes that access on.
final class ShareViewController: NSViewController {
    override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1)) }

    override func viewDidAppear() {
        super.viewDidAppear()
        Task { await handOver() }
    }

    private func handOver() async {
        guard let context = extensionContext else { return }
        let providers = context.inputItems.compactMap { $0 as? NSExtensionItem }.flatMap { $0.attachments ?? [] }
        var files: [URL] = []
        for provider in providers { if let file = await SharedFile.load(from: provider) { files.append(file) } }
        do {
            guard !files.isEmpty else { throw CocoaError(.fileReadUnknown) }
            let configuration = NSWorkspace.OpenConfiguration()
            // The box comes to the front by itself, and the user stays in their app.
            configuration.activates = false
            configuration.addsToRecentItems = false
            _ = try await NSWorkspace.shared.open(files, withApplicationAt: Self.app, configuration: configuration)
            context.completeRequest(returningItems: nil)
        } catch {
            context.cancelRequest(withError: error)
        }
    }

    /// Orbynx, which has this extension in `Contents/PlugIns`.
    private static let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
}

/// Something that the user shared, as a file.
private enum SharedFile {
    static func load(from provider: NSItemProvider) async -> URL? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier), let url = await url(from: provider), url.isFileURL { return url }
        // Such as a photo in Photos, which is no file that others can see.
        guard let type = [UTType.image, .movie, .audio, .pdf].first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) else { return nil }
        return await copy(from: provider, as: type)
    }

    private static func url(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    /// The file from the other app is gone after the call, so this keeps a copy.
    private static func copy(from provider: NSItemProvider, as type: UTType) async -> URL? {
        removeOldCopies()
        return await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                continuation.resume(returning: url.flatMap(keep))
            }
        }
    }

    private nonisolated static let folder = URL.temporaryDirectory.appending(path: "shared", directoryHint: .isDirectory)

    private nonisolated static func keep(_ url: URL) -> URL? {
        let folder = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let target = folder.appending(path: url.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: target)
            return target
        } catch {
            return nil
        }
    }

    /// Orbynx can only read them, so nobody else deletes them. After a day, they are sent.
    private static func removeOldCopies() {
        let copies = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        for copy in copies {
            let created = (try? copy.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            if created.timeIntervalSinceNow < -86_400 { try? FileManager.default.removeItem(at: copy) }
        }
    }
}
