import Foundation
import Testing
@testable import orbynx_mac

@Suite("MessageFrame")
struct MessageFrameTests {
    /// Golden vector shared with Android: payload "hello".
    static let golden = (payload: Data("hello".utf8), frame: Data([0x00, 0x05, 0x68, 0x65, 0x6C, 0x6C, 0x6F]))

    @Test func encodesGoldenVector() throws {
        let frame = try MessageFrame.encode(Self.golden.payload)
        TestLog.log("frame = \(TestLog.hex(frame))")
        #expect(frame == Self.golden.frame)
    }

    @Test func decodesGoldenHeader() throws {
        #expect(try MessageFrame.payloadLength(header: Self.golden.frame.prefix(2)) == 5)
    }

    @Test func lengthIsBigEndian() throws {
        let frame = try MessageFrame.encode(Data(repeating: 0xAB, count: 0x0102))
        #expect(Array(frame.prefix(2)) == [0x01, 0x02])
        #expect(frame.count == 2 + 0x0102)
        #expect(try MessageFrame.payloadLength(header: Data([0x01, 0x02])) == 0x0102)
    }

    @Test func acceptsMaximumPayload() throws {
        let frame = try MessageFrame.encode(Data(count: 65_535))
        #expect(Array(frame.prefix(2)) == [0xFF, 0xFF])
        #expect(try MessageFrame.payloadLength(header: Data([0xFF, 0xFF])) == 65_535)
    }

    @Test func rejectsOversizedPayload() {
        #expect(throws: NetworkError.frameTooLarge(65_536)) {
            try MessageFrame.encode(Data(count: 65_536))
        }
    }

    @Test func rejectsEmptyFrames() {
        #expect(throws: NetworkError.emptyFrame) { try MessageFrame.encode(Data()) }
        #expect(throws: NetworkError.emptyFrame) { try MessageFrame.payloadLength(header: Data([0, 0])) }
    }

    @Test func decodesHeaderFromSlice() throws {
        // A header taken from the middle of a buffer has a non-zero start index.
        let buffer = Data([0xEE, 0x00, 0x07, 0xEE])
        #expect(try MessageFrame.payloadLength(header: buffer[1..<3]) == 7)
    }
}
