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

    private var last: ClipboardSync.Item? { sync.history(of: "p").first }
    private var history: [String] { sync.history(of: "p").map(\.text) }

    @Test(arguments: ["Hi", "one\ntwo\r\n\tthree\n", "https://example.com/?q=1&b=ü#x", "Hé 👩‍💻 日本語 مرحبا"])
    func textArrivesUnchanged(text: String) {
        receive(1, text, seconds: 2)
        #expect(pasteboard.texts == [text])
        #expect(last == .init(id: 1, text: text, isTooLong: false, copiedAt: Self.now - 2, isPlaced: true))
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
        #expect(last?.isPlaced == false)
        sync.place(2, of: "p")
        #expect(pasteboard.texts.last == "b" && last?.isPlaced == true)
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
        #expect(pasteboard.puts == 0 && last?.text == "old")
    }

    // MARK: - History

    @Test func onlyTheLastTextsAreKept() {
        for id in 1...25 { receive(Int64(id), "text \(id)") }
        #expect(history == (6...25).reversed().map { "text \($0)" })
    }

    @Test func aTextThatIsCopiedAgainMovesToTheTop() {
        for (id, text) in ["a", "b", "c", "a"].enumerated() { receive(Int64(id), text) }
        #expect(history == ["a", "c", "b"])
        #expect(last?.id == 3)
    }

    @Test func anEarlierTextCanBeUsedAgain() {
        receive(1, "a")
        receive(2, "b")
        sync.place(1, of: "p")
        #expect(pasteboard.texts == ["a", "b", "a"] && history == ["b", "a"], "it keeps its place")
        sync.place(9, of: "p")
        #expect(pasteboard.puts == 3)
    }

    @Test func whatTheUserRemovedDoesNotComeBack() {
        receive(1, "a")
        receive(2, "b")
        sync.remove(2, of: "p")
        #expect(history == ["a"])
        receive(2, "b", seconds: 30)
        #expect(history == ["a"], "the phone sends its last text again after a lost connection")
        sync.clear("p")
        receive(2, "b", seconds: 40)
        #expect(history.isEmpty && pasteboard.puts == 2)
        receive(3, "b")
        #expect(history == ["b"], "a new copy of it")
    }

    @Test func eachDeviceHasItsOwn() {
        receive(1, "a")
        sync.received(.init(id: 1, text: "b"), from: "q")
        sync.clear("p")
        #expect(history.isEmpty && sync.history(of: "q").map(\.text) == ["b"])
    }

    @Test func aTextThatIsTooLongIsShownOnlyUntilTheNext() {
        receive(1, "a")
        sync.received(.init(id: 2, text: "", tooLong: true), from: "p")
        #expect(sync.history(of: "p").map(\.isTooLong) == [true, false])
        receive(3, "b")
        #expect(history == ["b", "a"])
    }

    @Test func theSummaryIsOneLine() {
        receive(1, "\n\t one\n\n two\r\n" + String(repeating: "x", count: 5_000))
        #expect(last?.summary.hasPrefix("one two xxx") == true && (last?.summary.count ?? 0) <= 300)
    }

    // MARK: - What isn't placed

    @Test func aTextThatIsTooLongChangesNothing() {
        sync.received(.init(id: 1, text: "", tooLong: true), from: "p")
        sync.place(1, of: "p")
        #expect(pasteboard.puts == 0)
        #expect(last?.isTooLong == true && last?.isPlaced == false)
    }

    @Test func itCanBeTurnedOffForOneDevice() {
        #expect(sync.isOn("p"))
        sync.turn(false, for: "p")
        receive(1, "a")
        #expect(pasteboard.puts == 0 && last == nil)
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
        #expect(last == nil && sync.isOn("p") && !sync.isOn("q"))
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
