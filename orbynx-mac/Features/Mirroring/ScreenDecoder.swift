import CoreMedia
import Foundation
import OrbynxProtocol
import Synchronization
import VideoToolbox

/// Decodes the video of a phone's screen with VideoToolbox, on the video
/// hardware of this Mac. One for each time that mirroring starts.
nonisolated final class ScreenDecoder: ScreenReceiver {
    /// Called off the main actor, in the order of the frames. The shape comes
    /// with the first frame that has it, so that both change together.
    typealias Output = @Sendable (CVPixelBuffer, _ newShape: ScreenShape?) -> Void

    private struct State {
        var format: CMVideoFormatDescription?
        var session: VTDecompressionSession?
        var newShape: ScreenShape?
        /// Frames that failed since the last one that worked.
        var failures = 0
    }

    // Only the task that receives messages uses it, and never at the same time.
    private let state = Mutex(State())
    private let output: Output

    /// A phone starts over after each failure. If that doesn't help, nothing does.
    private static let maxFailures = 30

    init(output: @escaping Output) { self.output = output }

    deinit { state.withLock { $0.session.map(VTDecompressionSessionInvalidate) } }

    func start(_ video: MirrorVideo) throws(MirrorEnd) {
        guard let format = H264.format(from: video.parameters) else { throw .unreadable }
        // The size in the parameter sets is what the decoder takes memory for.
        let size = CMVideoFormatDescriptionGetDimensions(format)
        guard MirrorVideo.pixels.contains(size.width), MirrorVideo.pixels.contains(size.height) else { throw .unreadable }
        var session: VTDecompressionSession?
        VTDecompressionSessionCreate(
            allocator: nil, formatDescription: format, decoderSpecification: nil,
            // Pictures that the GPU can draw without a copy.
            imageBufferAttributes: [
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true,
            ] as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &session
        )
        guard let session else { throw .unreadable }
        VTSessionSetProperty(session, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        state.withLock {
            $0.session.map(VTDecompressionSessionInvalidate)
            ($0.format, $0.session, $0.newShape) = (format, session, ScreenShape(video))
        }
    }

    func show(_ frame: Data) throws(MirrorEnd) -> Bool {
        try state.withLock { state throws(MirrorEnd) in
            guard let session = state.session, let format = state.format else { return false }
            // Without flags, it returns when the picture is ready. So the next
            // frame waits, and the phone never sends faster than this Mac decodes.
            nonisolated(unsafe) var picture: CVPixelBuffer?
            if let sample = H264.sample(of: frame, format: format) {
                VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
                    if status == noErr { picture = image }
                }
            }
            guard let picture else {
                state.failures += 1
                guard state.failures < Self.maxFailures else { throw .unreadable }
                return false
            }
            state.failures = 0
            output(picture, state.newShape)
            state.newShape = nil
            return true
        }
    }
}
