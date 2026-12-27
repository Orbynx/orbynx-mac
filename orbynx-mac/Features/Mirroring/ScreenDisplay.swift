import AVFoundation
import Synchronization

/// Draws decoded pictures of a phone's screen, each as soon as it is there.
/// The pictures stay on the GPU.
///
/// `@unchecked`: the renderer may be used from any thread, but only one at a
/// time. `state` makes sure of that.
nonisolated final class ScreenDisplay: @unchecked Sendable {
    private struct State {
        /// Pictures of an earlier run are ignored: one can still be on its way after a stop.
        var run = 0
        var isOn = false
        var format: CMVideoFormatDescription?
        /// To draw it again when the page comes back.
        var last: CMSampleBuffer?
    }

    /// Shows the pictures. Only for the main actor.
    let layer: AVSampleBufferDisplayLayer
    private let renderer: AVSampleBufferVideoRenderer
    private let state = Mutex(State())

    @MainActor init() {
        layer = AVSampleBufferDisplayLayer()
        // While the phone is being turned, the shape of the view changes a moment after the picture.
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = .black
        renderer = layer.sampleBufferRenderer
    }

    /// - Returns: the run that `show` needs.
    func start() -> Int {
        state.withLock {
            $0.run += 1
            $0.isOn = true
            return $0.run
        }
    }

    /// Removes the picture. Nothing of the phone stays on this Mac.
    func clear() {
        state.withLock {
            ($0.isOn, $0.format, $0.last) = (false, nil, nil)
            renderer.flush(removingDisplayedImage: true, completionHandler: nil)
        }
    }

    func show(_ picture: CVPixelBuffer, of run: Int) {
        state.withLock { state in
            guard state.isOn, state.run == run else { return }
            if state.format.map({ CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: picture) }) != true {
                state.format = nil
                CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: picture, formatDescriptionOut: &state.format)
            }
            guard let format = state.format, let sample = Self.sample(of: picture, format: format) else { return }
            state.last = sample
            draw(sample)
        }
    }

    /// The layer has a new view. macOS may have dropped its picture, and a phone
    /// where nothing moves sends no other.
    func redraw() {
        state.withLock { if $0.isOn, let last = $0.last { draw(last) } }
    }

    private func draw(_ sample: CMSampleBuffer) {
        // For example after the Mac slept.
        if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
        renderer.enqueue(sample)
    }

    private static func sample(of picture: CVPixelBuffer, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo.invalid
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: picture, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample
        )
        guard let sample else { return nil }
        // Without waiting for a time: the newest picture is the right one.
        if let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary], let first = all.first {
            first[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        return sample
    }
}
