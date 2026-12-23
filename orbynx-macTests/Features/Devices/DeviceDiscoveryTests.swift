import CryptoKit
import Foundation
import Network
import Testing
@testable import orbynx_mac

/// Which endpoints belong to a linked device. Real Bonjour is not used here:
/// it needs the user's permission and depends on the network.
@Suite("DeviceDiscovery")
struct DeviceDiscoveryTests {
    private let store: TrustedDeviceStore
    private let discovery: DeviceDiscovery

    init() throws {
        store = try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true))
        discovery = DeviceDiscovery(store: store)
    }

    private func link(_ id: String) throws -> LinkedDevice {
        try store.addTrustedDevice(
            id: id,
            details: DeviceDetails(name: id, model: "Google Pixel 9", operatingSystem: "Android 16", kind: .phone),
            publicKey: Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
        )
    }

    private func service(_ device: LinkedDevice, suffix: String = "") -> NWEndpoint {
        service(named: OrbynxService.name(fingerprint: device.fingerprint) + suffix)
    }

    private func service(named name: String) -> NWEndpoint {
        .service(name: name, type: OrbynxService.type, domain: "local.", interface: nil)
    }

    @Test func namesFollowTheContract() {
        let zeroKey = DeviceIdentity.fingerprint(ofPublicKeyData: Data(repeating: 0, count: 32))
        #expect(OrbynxService.name(fingerprint: zeroKey) == "66687aadf862bd77")
        #expect(OrbynxService.originalName("66687aadf862bd77") == "66687aadf862bd77")
        #expect(OrbynxService.originalName("66687aadf862bd77 (2)") == "66687aadf862bd77")
        for other in ["", "66687aadf862bd7", "66687aadf862bd776", "66687aadf862bd77-x", "66687AADF862BD77"] {
            #expect(OrbynxService.originalName(other) != "66687aadf862bd77", "\(other)")
        }
    }

    @Test func theAppDeclaresTheServiceType() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String] == [OrbynxService.type])
    }

    @Test func findsEachDeviceByItsName() throws {
        let (first, second) = (try link("first"), try link("second"))
        #expect(discovery.endpoints(of: first).isEmpty)
        discovery.servicesChanged(to: [service(first), service(second), service(named: "0123456789abcdef")])
        #expect(discovery.endpoints(of: first) == [service(first)])
        #expect(discovery.endpoints(of: second) == [service(second)])
        discovery.servicesChanged(to: [service(second)])
        #expect(discovery.endpoints(of: first).isEmpty)
    }

    @Test func aRenamedServiceIsTheSameDevice() throws {
        let device = try link("phone")
        let both: Set = [service(device), service(device, suffix: " (2)")] // One of them may be stale.
        discovery.servicesChanged(to: both)
        #expect(discovery.endpoints(of: device) == both)
    }

    @Test func manyServicesWithOneNameAreNotAllUsed() throws {
        let device = try link("phone")
        let many = Set((2..<50).map { service(device, suffix: " (\($0))") })
        discovery.servicesChanged(to: many)
        let used = discovery.endpoints(of: device)
        #expect(used.count == 4)
        discovery.servicesChanged(to: many)
        #expect(discovery.endpoints(of: device) == used, "the same list gives the same endpoints")
    }
}
