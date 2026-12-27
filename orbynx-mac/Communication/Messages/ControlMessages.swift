import Foundation
import OrbynxProtocol

/// What this Mac's user does with the phone's screen. It can be a password:
/// never log it.
nonisolated enum ControlInput: Equatable, Sendable {
    /// One finger. `place` is in pixels of the video, whose size is `video`.
    case touch(TouchScreen.Phase, at: CGPoint, in: CGSize, time: TimeInterval)
    case key(PressKey.Key)
    case text(String)

    /// - Parameter screen: the `id` of its `StartMirror`.
    /// - Returns: more than one for a long text, and none for what the phone would refuse.
    func messages(for screen: Int32) -> [PeerMessage.Content] {
        switch self {
        case .touch(let phase, let place, let video, let time):
            guard let touch = TouchScreen(id: screen, phase: phase, at: place, in: video, time: time) else { return [] }
            return [.touchScreen(touch)]
        case .key(let key):
            var message = PressKey()
            (message.id, message.key) = (screen, key)
            return [.pressKey(message)]
        case .text(let text):
            return TypeText.parts(of: text).map { part in
                var message = TypeText()
                (message.id, message.text) = (screen, part)
                return .typeText(message)
            }
        }
    }
}

nonisolated extension TouchScreen {
    /// A finger outside the screen is at its edge.
    init?(id: Int32, phase: Phase, at place: CGPoint, in video: CGSize, time: TimeInterval) {
        guard place.x.isFinite, place.y.isFinite, time.isFinite, time >= 0,
              MirrorVideo.pixels.contains(Int32(clamping: Int(video.width))), MirrorVideo.pixels.contains(Int32(clamping: Int(video.height)))
        else { return nil }
        self.init()
        (self.id, self.phase) = (id, phase)
        (width, height) = (Int32(video.width), Int32(video.height))
        x = Int32(min(max(0, place.x.rounded(.down)), video.width - 1))
        y = Int32(min(max(0, place.y.rounded(.down)), video.height - 1))
        self.time = Int64(time * 1000)
    }
}

nonisolated extension TypeText {
    /// In UTF-16 units. A shared contract with Android, like the characters.
    static let maxLength = 1000
    /// More than anyone types: only pasting can reach it.
    static let maxTotal = 20_000

    /// Without the characters that the phone refuses. No character is split.
    static func parts(of text: String) -> [String] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var parts: [String] = [], part = "", length = 0, total = 0
        for character in lines {
            let isAllowed = character.unicodeScalars.allSatisfy { $0 == "\n" || $0 == "\t" || $0.properties.generalCategory != .control }
            let size = character.utf16.count
            guard isAllowed, size <= maxLength else { continue }
            total += size
            if total > maxTotal { break }
            if length + size > maxLength {
                parts.append(part)
                (part, length) = ("", 0)
            }
            part.append(character)
            length += size
        }
        return part.isEmpty ? parts : parts + [part]
    }
}
