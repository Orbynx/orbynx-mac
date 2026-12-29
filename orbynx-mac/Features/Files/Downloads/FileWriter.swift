import Foundation
import OrbynxProtocol
import Synchronization

/// How much of a file is on the disk, and of which version. An interrupted
/// download goes on from here.
nonisolated struct FilePart: Equatable, Sendable {
    var received: Int64 = 0
    /// What the phone said about the file. `nil` before it started.
    var size: Int64?
    var modified: Int64?
}

/// Writes one file while it arrives. One for each attempt: a part that is late
/// must never end up in the next one.
nonisolated final class FileWriter: FileReceiver {
    private struct State {
        /// `nil` after `close`.
        var handle: FileHandle?
        var size: Int64?
        var modified: Int64?
        var path = ""
    }

    private let earlier: FilePart
    private let state: Mutex<State>
    /// Outside of the lock, which is held while the disk is busy.
    private let count: Atomic<Int64>
    private let announcedSize = Atomic<Int64>(-1)

    /// How many bytes of the file are on the disk, with those of earlier attempts.
    var received: Int64 { count.load(ordering: .relaxed) }
    /// `nil` before the phone started.
    var size: Int64? {
        let size = announcedSize.load(ordering: .relaxed)
        return size < 0 ? nil : size
    }

    /// What the phone calls a file that it offered. Untrusted, and empty for others.
    var path: String { state.withLock { $0.path } }

    private init(handle: FileHandle, after earlier: FilePart) {
        self.earlier = earlier
        state = Mutex(State(handle: handle))
        count = Atomic(earlier.received)
    }

    /// Goes on after `part` of the file at `url`, or makes a new file.
    @concurrent static func open(_ url: URL, after part: FilePart) async throws -> FileWriter {
        let descriptor = Darwin.open(url.path(percentEncoded: false), O_WRONLY | O_CREAT | O_NOFOLLOW, 0o644)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        // Someone else changed it. The bytes that are missing would be zeros.
        guard try handle.seekToEnd() >= UInt64(part.received) else { throw FileTransferError.changed }
        try handle.truncate(atOffset: UInt64(part.received))
        return FileWriter(handle: handle, after: part)
    }

    func start(_ file: FileStart) throws(FileTransferError) {
        // The part on the disk must be from the same file.
        if earlier.received > 0, file.size != earlier.size || file.modified != earlier.modified { throw .changed }
        state.withLock { ($0.size, $0.modified, $0.path) = (file.size, file.modified, file.path) }
        announcedSize.store(file.size, ordering: .relaxed)
    }

    func write(_ bytes: Data) throws(FileTransferError) {
        do {
            try state.withLock { state in
                guard let handle = state.handle else { return }
                try handle.write(contentsOf: bytes)
                count.add(Int64(bytes.count), ordering: .relaxed)
            }
        } catch {
            throw .notSaved(error.localizedDescription)
        }
    }

    /// Nothing is written afterwards.
    /// - Returns: what is on the disk now.
    @concurrent func close() async -> FilePart {
        state.withLock { state in
            try? state.handle?.close()
            state.handle = nil
            return FilePart(received: received, size: state.size ?? earlier.size, modified: state.modified ?? earlier.modified)
        }
    }
}
