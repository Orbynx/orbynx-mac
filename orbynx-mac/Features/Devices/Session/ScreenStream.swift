import Foundation
import OrbynxProtocol
import Synchronization

/// Takes the video of a phone's screen while it arrives. Called one at a time,
/// off the main actor. An error ends the video and tells the phone to stop.
nonisolated protocol ScreenReceiver: AnyObject, Sendable {
    /// Before the first frame, and again whenever the video starts over.
    /// Validated.
    func start(_ video: MirrorVideo) throws(MirrorEnd)
    /// One whole frame: H.264 with start codes.
    ///
    /// - Returns: `false` if it couldn't be shown. The phone starts over then.
    func show(_ frame: Data) throws(MirrorEnd) -> Bool
}

/// The screen that a phone shows in one session. It puts large frames together
/// and answers each one, so that the phone knows how fast it may send.
///
/// The phone still sends a little after a stop. What belongs to a video that is
/// over is ignored.
nonisolated final class ScreenStream: Sendable {
    private struct Video {
        let id: Int32
        let receiver: any ScreenReceiver
        let continuation: CheckedContinuation<MirrorEnd, Never>
        /// Whether the phone has said what its frames look like.
        var isStarted = false
        /// The next frame must work without the ones before it.
        var expectsKey = true
        /// The number of the last whole frame.
        var last: Int32 = 0
        /// The first parts of the next frame.
        var parts = Data()
    }

    private let video = Mutex<Video?>(nil)
    private let send: @Sendable (PeerMessage.Content) -> Void

    init(send: @escaping @Sendable (PeerMessage.Content) -> Void) { self.send = send }

    /// Asks the phone. `continuation` is resumed when the video is over, for any reason.
    func start(_ id: Int32, to receiver: any ScreenReceiver, _ continuation: CheckedContinuation<MirrorEnd, Never>) {
        let previous = video.withLock { video in
            let previous = video
            video = Video(id: id, receiver: receiver, continuation: continuation)
            return previous
        }
        // The phone ends it by itself when it is asked again.
        previous?.continuation.resume(returning: .cancelled)
        send(.startMirror(.init(id: id)))
    }

    /// The screen that this Mac shows now. Before the first frame, there is nothing to control.
    var shownId: Int32? { video.withLock { $0?.isStarted == true ? $0?.id : nil } }

    /// Stops the video, also on the phone. Does nothing if it is over.
    func stop(_ id: Int32, because end: MirrorEnd = .cancelled) {
        if finish(id, end) { send(.stopMirror(.init(id: id))) }
    }

    /// The session is over.
    func end() {
        if let id = video.withLock({ $0?.id }) { finish(id, .disconnected) }
    }

    /// - Returns: `false` if the message is not about the screen.
    /// - Throws: `unexpectedMessage` if the phone breaks the contract. The
    ///   session must end then.
    func handle(_ message: PeerMessage.Content) throws(SecureChannelError) -> Bool {
        switch message {
        case .mirrorVideo(let start):
            guard start.isValid else { throw .unexpectedMessage }
            let receiver = try video.withLock { video throws(SecureChannelError) -> (any ScreenReceiver)? in
                guard video?.id == start.id else { return nil }
                guard video?.parts.isEmpty == true else { throw .unexpectedMessage }
                video?.isStarted = true
                video?.expectsKey = true
                return video?.receiver
            }
            do { try receiver?.start(start) } catch { stop(start.id, because: error) }
        case .mirrorFrame(let part):
            guard (1...MirrorFrame.maxPart).contains(part.content.count) else { throw .unexpectedMessage }
            guard let (receiver, frame) = try add(part) else { return true }
            do {
                // Not under the lock: decoding must not hold up a stop.
                let isShown = try receiver.show(frame)
                send(.mirrorFrameReceived(.init(id: part.id, number: part.number, needsKey: !isShown)))
            } catch {
                stop(part.id, because: error)
            }
        case .mirrorEnded(let ended):
            finish(ended.id, MirrorEnd(ended.reason))
        default:
            return false
        }
        return true
    }

    /// - Returns: the whole frame, if this was its last part.
    private func add(_ part: MirrorFrame) throws(SecureChannelError) -> (any ScreenReceiver, Data)? {
        try video.withLock { video throws(SecureChannelError) in
            guard var current = video, current.id == part.id else { return nil }
            guard current.isStarted, part.number > 0, part.number - 1 == current.last, part.key || !current.expectsKey,
                  current.parts.count + part.content.count <= MirrorFrame.maxFrame
            else { throw .unexpectedMessage }
            current.parts.append(part.content)
            defer { video = current }
            if part.more { return nil }
            let frame = current.parts
            (current.parts, current.last, current.expectsKey) = (Data(), part.number, false)
            return (current.receiver, frame)
        }
    }

    @discardableResult
    private func finish(_ id: Int32, _ end: MirrorEnd) -> Bool {
        let over = video.withLock { video -> Video? in
            guard video?.id == id else { return nil }
            defer { video = nil }
            return video
        }
        over?.continuation.resume(returning: end)
        return over != nil
    }
}
