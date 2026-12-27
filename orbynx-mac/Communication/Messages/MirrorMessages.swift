import Foundation
import OrbynxProtocol

nonisolated extension StartMirror {
    init(id: Int32) {
        self.init()
        self.id = id
    }
}

nonisolated extension StopMirror {
    init(id: Int32) {
        self.init()
        self.id = id
    }
}

nonisolated extension MirrorFrameReceived {
    /// - Parameter needsKey: this Mac couldn't show it, so the phone must start over.
    init(id: Int32, number: Int32, needsKey: Bool) {
        self.init()
        (self.id, self.number, self.needsKey) = (id, number, needsKey)
    }
}

/// These limits are a shared contract with Android. They keep a phone from
/// making this Mac take a lot of memory.
nonisolated extension MirrorVideo {
    static let pixels: ClosedRange<Int32> = 16...8192
    static let maxParameters = 4096
    static let maxCutouts = 4

    var isValid: Bool {
        [width, height].allSatisfy { Self.pixels.contains($0) && $0.isMultiple(of: 2) }
            && (1...Self.maxParameters).contains(parameters.count)
            && (0...min(width, height) / 2).contains(cornerRadius)
            && cutouts.count <= Self.maxCutouts
            && cutouts.allSatisfy { hole in
                // In 64 bits: the sum could be too large for 32.
                hole.left >= 0 && hole.top >= 0 && hole.width > 0 && hole.height > 0
                    && Int(hole.left) + Int(hole.width) <= Int(width) && Int(hole.top) + Int(hole.height) <= Int(height)
            }
    }
}

/// A picture of the phone's screen: never log or save one.
nonisolated extension MirrorFrame {
    static let maxPart = 65_000
    static let maxFrame = 8_000_000
}
