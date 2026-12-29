import Foundation
import OrbynxProtocol

/// Reads one file of this Mac for a phone that asked for it. It only reads.
nonisolated enum FileSender {
    enum Failure: Error {
        case notFound
        case unreadable
        /// It isn't the file it was when it was opened, or when the phone got the first part.
        case changed

        var reason: FileDownloadFailure.Reason {
            switch self {
            case .notFound: .notFound
            case .unreadable: .unreadable
            case .changed: .changed
            }
        }
    }

    /// Sends `fileStart` and every part, but not the last message.
    ///
    /// - Parameters:
    ///   - describe: adds to `fileStart`.
    ///   - check: called before each part. It throws if the phone may no longer have the file.
    /// - Returns: `false` if `send` stopped it.
    static func sendContent(
        of path: String, for request: FileDownloadRequest, describe: (inout FileStart) -> Void = { _ in },
        check: () throws -> Void = {}, _ send: (PeerMessage.Content) async -> Bool
    ) async throws -> Bool {
        // A pipe would wait here for someone who writes.
        let file = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        guard file >= 0 else { throw errno == ENOENT ? Failure.notFound : .unreadable }
        defer { close(file) }
        guard let version = Version(file: file) else { throw Failure.notFound }
        guard (0...version.size).contains(request.offset) else { throw Failure.changed }
        var start = FileStart(id: request.id, size: version.size, modified: max(0, version.seconds))
        describe(&start)
        guard await send(.fileStart(start)) else { return false }
        var position = request.offset
        while position < version.size {
            try check()
            var bytes = Data(count: Int(min(Int64(FileData.chunkLength), version.size - position)))
            let count = bytes.withUnsafeMutableBytes { pread(file, $0.baseAddress, $0.count, position) }
            guard count >= 0 else { throw Failure.unreadable }
            guard count > 0 else { throw Failure.changed }
            position += Int64(count)
            guard await send(.fileData(.init(id: request.id, content: bytes.prefix(count)))) else { return false }
        }
        // Otherwise the phone could have one half of the old file and one of the new.
        guard Version(path: path) == version else { throw Failure.changed }
        return true
    }

    private struct Version: Equatable {
        let size: Int64
        let seconds: Int64
        private let nanoseconds: Int
        private let number: UInt64

        /// `nil` if it isn't a normal file.
        init?(file: Int32) { self.init { fstat(file, &$0) } }
        init?(path: String) { self.init { lstat(path, &$0) } }

        private init?(_ read: (inout stat) -> Int32) {
            var info = stat()
            guard read(&info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
            (size, seconds) = (info.st_size, Int64(info.st_mtimespec.tv_sec))
            (nanoseconds, number) = (info.st_mtimespec.tv_nsec, info.st_ino)
        }
    }
}
