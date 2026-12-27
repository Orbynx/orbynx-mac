import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("ClipboardSync")
final class ClipboardSyncTests {
    private final class FakePasteboard: Pasteboard {
        private(set) var changeCount = 0
        private(set) var texts: [String] = []
        /// What `ClipboardSync` put there.
        private(set) var puts = 0

        func put(_ text: String) {
            puts += 1
            copy(text)
        }

        /// By the user, in any app.
        func copy(_ text: String) {
            changeCount += 1
            texts.append(text)
        }
    }

    private let pasteboard = FakePasteboard()
    private let suite = "ClipboardSyncTests-\(UUID())"
    private let defaults: UserDefaults
    private let sync: ClipboardSync
    private static let now = Date(timeIntervalSince1970: 1_798_100_000)

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suite))
        sync = ClipboardSync(pasteboard: pasteboard, defaults: defaults, now: { Self.now })
    }

    isolated deinit { defaults.removePersistentDomain(forName: suite) }

    private func receive(_ id: Int64, _ text: String, seconds: Int64 = 0) {
        sync.received(.init(id: id, text: text, seconds: seconds), from: "p")
    }

    @Test(arguments: ["Hi", "one\ntwo\r\n\tthree\n", "https://example.com/?q=1&b=ü#x", "Hé 👩‍💻 日本語 مرحبا"])
    func textArrivesUnchanged(text: String) {
        receive(1, text, seconds: 2)
        #expect(pasteboard.texts == [text])
        #expect(sync.last(from: "p") == .init(id: 1, text: text, isTooLong: false, copiedAt: Self.now - 2, isPlaced: true))
    }

    // MARK: - Duplicates

    @Test func theSameCopyIsPlacedOnce() {
        receive(1, "a")
        pasteboard.copy("mine")
        receive(1, "a")
        #expect(pasteboard.texts == ["a", "mine"], "the phone sends its last text again after a refresh")
    }

    @Test func theSameTextIsPlacedAgainOnlyIfItIsGone() {
        receive(1, "a")
        receive(2, "a")
        #expect(pasteboard.puts == 1)
        pasteboard.copy("mine")
        receive(3, "a")
        #expect(pasteboard.texts == ["a", "mine", "a"])
    }

    // MARK: - After a lost connection

    @Test func whatWasCopiedWhileThePhoneWasAwayArrives() {
        receive(1, "a")
        sync.disconnected("p")
        receive(2, "b", seconds: 3_600)
        #expect(pasteboard.texts == ["a", "b"], "nothing was copied here meanwhile")
    }

    @Test func itDoesNotReplaceWhatWasCopiedHere() {
        receive(1, "a")
        sync.disconnected("p")
        pasteboard.copy("mine")
        receive(2, "b", seconds: 61)
        #expect(pasteboard.texts == ["a", "mine"])
        #expect(sync.last(from: "p")?.isPlaced == false)
        sync.place(from: "p")
        #expect(pasteboard.texts.last == "b" && sync.last(from: "p")?.isPlaced == true)
    }

    @Test func whatWasCopiedJustNowAlwaysArrives() {
        sync.disconnected("p")
        pasteboard.copy("mine")
        receive(2, "b", seconds: 60)
        #expect(pasteboard.texts == ["mine", "b"])
    }

    /// Nobody knows what was copied on this Mac before.
    @Test func anOldTextIsNotPlacedAfterLaunch() {
        receive(1, "old", seconds: 600)
        #expect(pasteboard.puts == 0 && sync.last(from: "p")?.text == "old")
    }

    // MARK: - What isn't placed

    @Test func aTextThatIsTooLongChangesNothing() {
        sync.received(.init(id: 1, text: "", tooLong: true), from: "p")
        sync.place(from: "p")
        #expect(pasteboard.puts == 0)
        #expect(sync.last(from: "p")?.isTooLong == true && sync.last(from: "p")?.isPlaced == false)
    }

    @Test func itCanBeTurnedOffForOneDevice() {
        #expect(sync.isOn("p"))
        sync.turn(false, for: "p")
        receive(1, "a")
        #expect(pasteboard.puts == 0 && sync.last(from: "p") == nil)
        sync.received(.init(id: 1, text: "b"), from: "q")
        #expect(pasteboard.texts == ["b"])

        #expect(!ClipboardSync(pasteboard: pasteboard, defaults: defaults).isOn("p"), "it is saved")
        sync.turn(true, for: "p")
        #expect(ClipboardSync(pasteboard: pasteboard, defaults: defaults).isOn("p"))
        receive(1, "a")
        #expect(pasteboard.texts == ["b", "a"])
    }

    @Test func aRemovedDeviceIsForgotten() {
        receive(1, "a")
        sync.turn(false, for: "p")
        sync.turn(false, for: "q")
        sync.keep(only: ["q"])
        #expect(sync.last(from: "p") == nil && sync.isOn("p") && !sync.isOn("q"))
        #expect(!ClipboardSync(pasteboard: pasteboard, defaults: defaults).isOn("q"))
    }

    // MARK: - Status

    @Test func theStatusSaysWhatIsMissing() {
        func status(_ isOn: Bool, _ isConnected: Bool, _ access: Bool?, isOutdated: Bool = false) -> ClipboardStatus {
            ClipboardStatus(isOn: isOn, isConnected: isConnected, access: access, isOutdated: isOutdated)
        }
        #expect(status(true, true, true) == .on)
        #expect(status(true, true, false) == .noAccess)
        #expect(status(true, true, nil) == .waiting)
        #expect(status(true, true, nil, isOutdated: true) == .outdated)
        #expect(status(true, false, nil) == .offline)
        #expect(status(false, true, nil) == .off && status(false, false, nil) == .off)
    }
}
