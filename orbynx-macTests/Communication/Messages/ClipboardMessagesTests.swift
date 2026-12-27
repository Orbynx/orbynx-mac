import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("Clipboard messages")
struct ClipboardMessagesTests {
    @Test func textIsValidUpToTheLimit() {
        #expect(ClipboardText(id: 1, text: " a\n").isValid)
        #expect(ClipboardText(id: 1, text: String(repeating: "ä", count: 32_500), seconds: .max).isValid)
        #expect(!ClipboardText(id: 1, text: String(repeating: "ä", count: 32_500) + "a").isValid)
        #expect(!ClipboardText(id: 1, text: "a", seconds: -1).isValid)
    }

    @Test(arguments: ["", " ", "\n\t \u{a0}"])
    func blankTextIsInvalid(text: String) {
        #expect(!ClipboardText(id: 1, text: text).isValid)
    }

    @Test func oneThatIsTooLongHasNoText() {
        #expect(ClipboardText(id: 1, text: "", tooLong: true).isValid)
        #expect(!ClipboardText(id: 1, text: "a", tooLong: true).isValid)
    }

    @Test func theLargestTextFitsInAFrame() throws {
        let text = ClipboardText(id: .max, text: String(repeating: "a", count: ClipboardText.maxBytes), seconds: .max)
        // Noise adds 16 bytes.
        #expect(try PeerMessage.Content.clipboardText(text).encoded().count + 16 <= 65_535)
    }
}
