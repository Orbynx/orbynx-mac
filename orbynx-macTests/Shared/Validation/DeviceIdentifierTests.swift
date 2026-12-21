import Testing
@testable import orbynx_mac

@Suite("DeviceIdentifier")
struct DeviceIdentifierTests {
    @Test(arguments: ["a", "android-7f3a9c21", "A.b_c-9", String(repeating: "z", count: 128)])
    func acceptsValidIds(_ id: String) {
        #expect(DeviceIdentifier.isValid(id))
    }

    @Test(arguments: ["", " ", "a b", "a/b", "a:b", "é", "١٢٣", "a\u{0}", String(repeating: "z", count: 129)])
    func rejectsInvalidIds(_ id: String) {
        #expect(!DeviceIdentifier.isValid(id))
    }
}
