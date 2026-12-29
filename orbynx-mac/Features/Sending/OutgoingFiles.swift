import Foundation
import OrbynxProtocol
import Synchronization

/// Every file in one sending, in the order of their numbers, and how far each
/// one is. Folders are looked through once, before the phone is asked.
nonisolated final class OutgoingFiles: Sendable {
    enum Failure: Error {
        case empty
        case tooMany
    }

    struct Item: Sendable {
        let url: URL
        /// For the phone: with the folders from the top of the sending.
        let path: String
        let size: Int64
    }

    /// How much has left this Mac.
    struct Progress: Equatable, Sendable {
        var sent: Int64 = 0
        var total: Int64
        var filesDone = 0
        /// Whether the phone asked for any file, so it wants them.
        var isAccepted = false
    }

    let items: [Item]
    private let state: Mutex<State>

    private struct State {
        var progress: Progress
        /// Of the files that the phone asked for, by number.
        var positions: [Int32: Int64] = [:]
        var sizes: [Int32: Int64] = [:]
        var done: Set<Int32> = []
    }

    var progress: Progress { state.withLock { $0.progress } }

    /// - Throws: `Failure`
    @concurrent static func find(in files: [BoxFile]) async throws -> OutgoingFiles {
        var items: [Item] = []
        // Files from different folders can have the same name.
        var taken: Set<String> = []
        for file in files {
            let base = Self.label(file.name)
            let name = (1...).lazy.map { LocalName.numbered(base, $0) }.first { taken.insert($0.lowercased()).inserted }!
            if file.isFolder {
                try add(contentsOf: file.url, as: name, to: &items)
            } else {
                items.append(Item(url: file.url, path: name, size: file.size ?? 0))
            }
            if items.count > FileOffer.maxFiles { throw Failure.tooMany }
        }
        if items.isEmpty { throw Failure.empty }
        return OutgoingFiles(items)
    }

    private init(_ items: [Item]) {
        self.items = items
        let total = items.reduce(Int64(0)) { $0 + $1.size }
        state = Mutex(State(progress: Progress(total: total)))
    }

    /// Without hidden files, which the user doesn't see in Finder either, and
    /// without links, which could lead anywhere.
    private static func add(contentsOf folder: URL, as path: String, to items: inout [Item]) throws {
        try Task.checkCancellation()
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        // One that can't be read is left out, like a file that can't.
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        for url in urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            guard let values = try? url.resourceValues(forKeys: keys) else { continue }
            let path = path + "/" + label(url.lastPathComponent)
            guard path.utf8.count <= FileStart.maxPathLength else { continue }
            if values.isDirectory == true {
                try add(contentsOf: url, as: path, to: &items)
            } else if values.isRegularFile == true {
                items.append(Item(url: url, path: path, size: Int64(values.fileSize ?? 0)))
            }
            if items.count > FileOffer.maxFiles { throw Failure.tooMany }
        }
    }

    /// macOS can write "é" as two characters, which other systems show badly.
    private static func label(_ name: String) -> String { name.precomposedStringWithCanonicalMapping }

    /// The same files under one id. `read` counts what has left.
    func offered(as id: Int64, title: String) -> OfferedFiles {
        OfferedFiles(offer: .init(id: id, files: items.count, size: progress.total, title: title)) { request, send in
            await self.read(request, send)
        }
    }

    private func read(_ request: FileDownloadRequest, _ send: (PeerMessage.Content) async -> Bool) async {
        let number = request.offered.number
        guard items.indices.contains(Int(number) - 1) else {
            _ = await send(.downloadFailed(.init(id: request.id, reason: .notFound)))
            return
        }
        let item = items[Int(number) - 1]
        state.withLock { $0.progress.isAccepted = true }
        do {
            let isWhole = try await FileSender.sendContent(of: item.url.path(percentEncoded: false), for: request) { start in
                start.path = item.path
                if let type = BoxFile.type(of: item.url) { start.type = type }
            } _: { message in
                guard await send(message) else { return false }
                switch message {
                case .fileStart(let start): moved(number, to: request.offset, of: start.size)
                case .fileData(let part): moved(number, by: Int64(part.content.count))
                default: break
                }
                return true
            }
            guard isWhole, await send(.fileEnd(.init(id: request.id))) else { return }
        } catch {
            // The phone leaves it out, or asks again if it changed.
            moved(number, to: 0, of: nil)
            _ = await send(.downloadFailed(.init(id: request.id, reason: (error as? FileSender.Failure)?.reason ?? .unreadable)))
            return
        }
        finished(number)
    }

    /// - Parameter position: at most the size of the file, because the phone
    ///   can ask for any offset.
    /// - Parameter size: what the file has now. `nil` if that isn't known.
    private func moved(_ number: Int32, to position: Int64, of size: Int64?) {
        state.withLock { state in
            state.progress.sent += position - (state.positions.updateValue(position, forKey: number) ?? 0)
            if state.done.remove(number) != nil { state.progress.filesDone -= 1 }
            guard let size else { return }
            state.progress.total += size - (state.sizes.updateValue(size, forKey: number) ?? items[Int(number) - 1].size)
        }
    }

    private func moved(_ number: Int32, by count: Int64) {
        state.withLock { state in
            state.positions[number, default: 0] += count
            state.progress.sent += count
        }
    }

    private func finished(_ number: Int32) {
        state.withLock { if $0.done.insert(number).inserted { $0.progress.filesDone += 1 } }
    }
}
