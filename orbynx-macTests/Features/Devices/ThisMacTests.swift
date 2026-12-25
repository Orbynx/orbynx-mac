import Foundation
import OrbynxProtocol
import Testing
@testable import orbynx_mac

@Suite("ThisMac")
struct ThisMacTests {
    private let suite = "com.orbynx.tests.\(UUID().uuidString)"

    @Test func describesThisMacWithAStableRandomId() throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = DeviceDescription.thisMac(defaults: defaults)
        TestLog.log("\(first)")
        #expect(UUID(uuidString: first.id) != nil)
        #expect(first.kind == .computer)
        #expect(first.os.hasPrefix("macOS "))
        #expect(!first.model.isEmpty)
        #expect(DeviceDescription.thisMac(defaults: defaults) == first)

        defaults.set("not a valid id!", forKey: "orbynx.installation-id")
        #expect(DeviceIdentifier.isValid(DeviceDescription.thisMac(defaults: defaults).id))
    }

    /// The phone refuses a name that breaks its rules, so never send one.
    @Test(arguments: [
        (nil, "Mac"), ("", "Mac"), (" \n ", "Mac"), ("Ana’s Mac", "Ana’s Mac"), ("a\u{7}b\n", "ab"),
        (String(repeating: "x", count: 150), String(repeating: "x", count: 100)),
    ] as [(String?, String)])
    func sendsAValidName(computerName: String?, expected: String) throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(DeviceDescription.thisMac(defaults: defaults, computerName: computerName).name == expected)
    }
}
