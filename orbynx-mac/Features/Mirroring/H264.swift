import CoreMedia
import Foundation

/// H.264 as Android writes it, with a start code before each unit (Annex B),
/// for CoreMedia, which wants the length of each unit instead. Untrusted input.
nonisolated enum H264 {
    private enum Unit {
        static let sequenceParameters: UInt8 = 7
        static let pictureParameters: UInt8 = 8
    }

    /// The units in `stream`, without their start codes.
    static func units(in stream: Data) -> [Data] {
        // Fast enough for every frame also in a debug build.
        stream.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var units: [Data] = []
            var start: Int?
            func close(at end: Int) {
                guard let start, end > start else { return }
                units.append(Data(bytes[start..<end]))
            }
            var index = 0
            while let next = nextOne(in: bytes, from: index) {
                // A start code is 00 00 01. A third zero before it belongs to it too.
                if next >= 2, bytes[next - 1] == 0, bytes[next - 2] == 0 {
                    close(at: next >= 3 && bytes[next - 3] == 0 ? next - 3 : next - 2)
                    start = next + 1
                }
                index = next + 1
            }
            close(at: bytes.count)
            return units
        }
    }

    /// The position of the next byte with the value 1.
    private static func nextOne(in bytes: UnsafeRawBufferPointer, from index: Int) -> Int? {
        guard index < bytes.count, let base = bytes.baseAddress,
              let found = memchr(base + index, 1, bytes.count - index)
        else { return nil }
        return UnsafeRawPointer(found) - base
    }

    /// What a decoder needs to know before the first frame.
    ///
    /// - Returns: `nil` if `parameters` isn't one sequence and one or more picture parameter sets.
    static func format(from parameters: Data) -> CMVideoFormatDescription? {
        let sets = units(in: parameters)
        let types = sets.map { $0[$0.startIndex] & 0x1F }
        guard types.count(where: { $0 == Unit.sequenceParameters }) == 1, types.contains(Unit.pictureParameters),
              types.allSatisfy({ $0 == Unit.sequenceParameters || $0 == Unit.pictureParameters })
        else { return nil }
        var format: CMVideoFormatDescription?
        // The pointers must stay valid together, so the sets lie in one buffer.
        let sizes = sets.map(\.count)
        let status = Data(sets.joined()).withUnsafeBytes { bytes in
            let base = bytes.bindMemory(to: UInt8.self).baseAddress!
            var offset = 0
            let pointers = sizes.map { size in
                defer { offset += size }
                return base + offset
            }
            return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: nil, parameterSetCount: sizes.count, parameterSetPointers: pointers, parameterSetSizes: sizes,
                nalUnitHeaderLength: 4, formatDescriptionOut: &format
            )
        }
        return status == noErr ? format : nil
    }

    /// One frame for the decoder.
    ///
    /// - Returns: `nil` if there is no picture in it.
    static func sample(of frame: Data, format: CMVideoFormatDescription) -> CMSampleBuffer? {
        var content = Data(capacity: frame.count + 16)
        for unit in units(in: frame) {
            // Some encoders repeat the parameter sets, which `format` has already.
            guard ![Unit.sequenceParameters, Unit.pictureParameters].contains(unit[unit.startIndex] & 0x1F) else { continue }
            withUnsafeBytes(of: UInt32(unit.count).bigEndian) { content.append(contentsOf: $0) }
            content.append(unit)
        }
        guard !content.isEmpty else { return nil }
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: content.count, blockAllocator: nil, customBlockSource: nil,
            offsetToData: 0, dataLength: content.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        ) == noErr, let block else { return nil }
        let copied = content.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: content.count)
        }
        guard copied == noErr else { return nil }
        var sample: CMSampleBuffer?
        // Without a time: each frame is shown as soon as it is here.
        CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 0,
            sampleTimingArray: nil, sampleSizeEntryCount: 1, sampleSizeArray: [content.count], sampleBufferOut: &sample
        )
        return sample
    }
}
