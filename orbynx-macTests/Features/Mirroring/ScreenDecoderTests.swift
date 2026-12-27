import CoreMedia
import Foundation
import OrbynxProtocol
import Synchronization
import Testing
import VideoToolbox
@testable import orbynx_mac

/// Off the main actor, like the real one: encoding would hold up other tests.
@Suite("Screen decoder", .timeLimit(.minutes(1)))
nonisolated struct ScreenDecoderTests {
    // MARK: - Start codes

    @Test(arguments: [
        ([], []), ([1, 2, 3], []), ([0, 0, 1], []), ([0, 0, 0, 1], []),
        ([0, 0, 1, 7], [[7]]), ([0, 0, 0, 1, 7, 8], [[7, 8]]),
        ([0, 0, 0, 1, 7, 1, 0, 0, 1, 8, 0, 1], [[7, 1], [8, 0, 1]]),
        ([0, 0, 1, 7, 0, 0, 0, 1, 0, 0, 1, 8], [[7], [8]]),
        ([9, 0, 0, 1, 7, 1, 1, 1], [[7, 1, 1, 1]]),
    ] as [([UInt8], [[UInt8]])])
    func splitsAtStartCodes(stream: [UInt8], units: [[UInt8]]) {
        #expect(H264.units(in: Data(stream)).map(Array.init) == units)
        #expect(H264.units(in: (Data([5]) + stream).dropFirst()).map(Array.init) == units, "a slice")
    }

    @concurrent @Test func parametersMustBeWhatTheySay() async throws {
        let (parameters, frames) = try TestVideo.encode(width: 64, height: 128, grays: [100])
        let format = try #require(H264.format(from: parameters))
        #expect(CMVideoFormatDescriptionGetDimensions(format).height == 128)
        for bad in [Data(), Data("hello".utf8), PeerMessageTests.screen.parameters.prefix(6), parameters + parameters, parameters + frames[0], Data(count: 4096)] {
            #expect(H264.format(from: bad) == nil)
        }
    }

    // MARK: - Decoding

    private final class Pictures: Sendable {
        struct Picture: Equatable { let width: Int, height: Int, gray: Int, shape: ScreenShape? }
        let all = Mutex<[Picture]>([])

        /// With its average brightness.
        func add(_ picture: CVPixelBuffer, _ shape: ScreenShape?) {
            // Only the GPU can read the form that the video hardware makes.
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(picture, options: nil, imageOut: &image)
            var gray: UInt8 = 0
            let context = CGContext(data: &gray, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            if let image { context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
            context?.flush()
            let (width, height) = (CVPixelBufferGetWidth(picture), CVPixelBufferGetHeight(picture))
            all.withLock { $0.append(.init(width: width, height: height, gray: Int(gray), shape: shape)) }
        }
    }

    @concurrent @Test func showsEveryFrameInItsOrder() async throws {
        let pictures = Pictures()
        let decoder = ScreenDecoder { pictures.add($0, $1) }
        let upright = try TestVideo.encode(width: 864, height: 1920, grays: [40, 120, 200])
        #expect(try !decoder.show(upright.frames[0]), "nothing is known about it yet")
        try decoder.start(TestVideo.video(upright.parameters, width: 864, height: 1920))
        for frame in upright.frames { #expect(try decoder.show(frame)) }
        // Turned.
        let turned = try TestVideo.encode(width: 1920, height: 864, grays: [200])
        try decoder.start(TestVideo.video(turned.parameters, width: 1920, height: 864))
        #expect(try decoder.show(turned.frames[0]))

        let all = pictures.all.withLock { $0 }
        #expect(all.map(\.width) == [864, 864, 864, 1920])
        #expect(all[0].gray < all[1].gray && all[1].gray < all[2].gray)
        #expect(all.map { $0.shape?.isLandscape } == [false, nil, nil, true], "each shape once")
    }

    @concurrent @Test func damagedFramesNeverCrashAndAreGivenUp() async throws {
        let pictures = Pictures()
        let decoder = ScreenDecoder { pictures.add($0, $1) }
        let video = try TestVideo.encode(width: 64, height: 128, grays: [100])
        try decoder.start(TestVideo.video(video.parameters, width: 64, height: 128))
        #expect(try !decoder.show(Data("hello".utf8)))
        #expect(try decoder.show(video.frames[0]), "it goes on after a good one")
        #expect(throws: MirrorEnd.unreadable) { for _ in 0..<100 { _ = try decoder.show(Data([0, 0, 0, 1, 0x65, 0xFF, 0xFF])) } }
        #expect(throws: MirrorEnd.unreadable) { try decoder.start(PeerMessageTests.screen) }
        var random = SystemRandomNumberGenerator()
        let second = ScreenDecoder { pictures.add($0, $1) }
        try second.start(TestVideo.video(video.parameters, width: 64, height: 128))
        for _ in 0..<20 {
            var frame = video.frames[0]
            for _ in 0..<3 { frame[Int.random(in: 0..<frame.count, using: &random)] = .random(in: 0...255, using: &random) }
            _ = try second.show(frame)
        }
    }
}
