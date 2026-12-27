import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

/// What a phone says about its screen is untrusted.
@Suite("Mirror messages")
struct MirrorMessagesTests {
    private func video(_ change: (inout MirrorVideo) -> Void) -> MirrorVideo {
        var video = PeerMessageTests.screen
        change(&video)
        return video
    }

    @Test func theLimitsAreAllowed() {
        #expect(video { ($0.width, $0.height, $0.cornerRadius, $0.cutouts) = (16, 8192, 8, []) }.isValid)
        #expect(video { $0.parameters = Data(count: 4096) }.isValid)
        #expect(video { $0.cutouts = Array(repeating: $0.cutouts[0], count: 4) }.isValid)
        #expect(video { ($0.cutouts[0].left, $0.cutouts[0].top) = (800, 1856) }.isValid, "at the edge")
    }

    @Test func everythingElseIsRefused() {
        #expect(!MirrorVideo().isValid)
        for size: Int32 in [-2, 0, 14, 865, 8194, .max] {
            #expect(!video { $0.width = size }.isValid, "\(size)")
            #expect(!video { $0.height = size }.isValid, "\(size)")
        }
        #expect(!video { $0.parameters = Data() }.isValid)
        #expect(!video { $0.parameters = Data(count: 4097) }.isValid)
        #expect(!video { $0.cornerRadius = -1 }.isValid)
        #expect(!video { $0.cornerRadius = 433 }.isValid)
        #expect(!video { $0.cutouts = Array(repeating: $0.cutouts[0], count: 5) }.isValid)
        for (left, top, width, height): (Int32, Int32, Int32, Int32) in [
            (-1, 0, 5, 5), (0, -1, 5, 5), (0, 0, 0, 5), (0, 0, 5, 0), (860, 0, 5, 5), (0, 1916, 5, 5), (1, 0, .max, 5), (0, .max, 5, .max),
        ] {
            #expect(!video { ($0.cutouts[0].left, $0.cutouts[0].top, $0.cutouts[0].width, $0.cutouts[0].height) = (left, top, width, height) }.isValid)
        }
    }
}
