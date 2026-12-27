import CoreMedia
import Foundation
import OrbynxProtocol
import VideoToolbox

/// A real H.264 video in the form that Android sends: this Mac's own encoder,
/// with start codes. Each frame has one color.
nonisolated enum TestVideo {
    struct Failure: Error {}

    /// - Parameter grays: the brightness of each frame, 0 to 255.
    static func encode(width: Int, height: Int, grays: [UInt8]) throws -> (parameters: Data, frames: [Data]) {
        var session: VTCompressionSession?
        VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
            imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session
        )
        guard let session else { throw Failure() }
        defer { VTCompressionSessionInvalidate(session) }
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        var samples: [CMSampleBuffer] = []
        for (index, gray) in grays.enumerated() {
            let picture = try picture(width: width, height: height, gray: gray)
            nonisolated(unsafe) var encoded: CMSampleBuffer?
            VTCompressionSessionEncodeFrame(
                session, imageBuffer: picture, presentationTimeStamp: CMTime(value: Int64(index), timescale: 60), duration: .invalid, frameProperties: nil, infoFlagsOut: nil
            ) { _, _, sample in encoded = sample }
            VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid)
            guard let encoded else { throw Failure() }
            samples.append(encoded)
        }
        guard let format = samples.first.flatMap(CMSampleBufferGetFormatDescription) else { throw Failure() }
        var parameters = Data()
        for index in 0..<2 {
            var set: UnsafePointer<UInt8>?
            var size = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: index, parameterSetPointerOut: &set, parameterSetSizeOut: &size, parameterSetCountOut: nil, nalUnitHeaderLengthOut: nil)
            guard let set else { throw Failure() }
            parameters += [0, 0, 0, 1] + Data(bytes: set, count: size)
        }
        return (parameters, try samples.map(withStartCodes))
    }

    static func video(_ parameters: Data, width: Int32, height: Int32) -> MirrorVideo {
        var video = MirrorVideo()
        (video.id, video.width, video.height, video.parameters) = (1, width, height, parameters)
        return video
    }

    private static func picture(width: Int, height: Int, gray: UInt8) throws -> CVPixelBuffer {
        var picture: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &picture)
        guard let picture else { throw Failure() }
        CVPixelBufferLockBaseAddress(picture, [])
        memset(CVPixelBufferGetBaseAddress(picture)!, Int32(gray), CVPixelBufferGetDataSize(picture))
        CVPixelBufferUnlockBaseAddress(picture, [])
        return picture
    }

    private static func withStartCodes(_ sample: CMSampleBuffer) throws -> Data {
        guard let content = try CMSampleBufferGetDataBuffer(sample)?.dataBytes() else { throw Failure() }
        var (result, index) = (Data(), 0)
        while index + 4 <= content.count {
            let size = content[index..<index + 4].reduce(0) { $0 << 8 | Int($1) }
            result += [0, 0, 0, 1] + content[index + 4..<index + 4 + size]
            index += 4 + size
        }
        return result
    }
}
