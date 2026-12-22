import CryptoKit
import Foundation
import Network
import Testing
@testable import orbynx_mac

/// Discovery with a simulated network. Real Bonjour is not used here: it
/// needs the user's permission and depends on the network.
@Suite("DeviceDiscovery", .timeLimit(.minutes(1)))
struct DeviceDiscoveryTests {
    /// Which services accept a connection, and which were asked.
    final class Network {
        var answering: Set<NWEndpoint> = []
        /// This many next checks get no answer.
        var lost = 0
        private(set) var asked: [NWEndpoint] = []

        func answers(_ endpoint: NWEndpoint) async -> Bool {
            asked.append(endpoint)
            await Task.yield()
            if lost > 0 {
                lost -= 1
                return false
            }
            return answering.contains(endpoint)
        }
    }

    private let network = Network()
    private let store: TrustedDeviceStore
    private let discovery: DeviceDiscovery
    private static let linkedAt = Date(timeIntervalSince1970: 1_800_000_000)
    private static let seenAt = linkedAt + 3600

    init() throws {
        let network = network
        store = try TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true), now: { Self.linkedAt })
        discovery = DeviceDiscovery(
            store: store, checkInterval: .milliseconds(10),
            now: { Self.seenAt }, answers: network.answers
        )
    }

    @discardableResult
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

    private func status(_ id: String) -> LinkedDevice.Status? { discovery.devices.first { $0.id == id }?.status }

    private func wait(
        for condition: () -> Bool, _ what: Comment, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(condition(), what, sourceLocation: sourceLocation)
    }

    /// Long enough for several checks.
    private func waitForChecks(_ count: Int = 4) async throws {
        let target = network.asked.count + count
        try await wait(for: { network.asked.count >= target }, "checks go on")
    }

    // MARK: - Names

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

    // MARK: - Status

    @Test func onlyADeviceThatAnswersIsNearby() async throws {
        let (here, gone, unlisted) = (try link("here"), try link("gone"), try link("unlisted"))
        network.answering = [service(here), service(unlisted)]
        #expect(discovery.devices.map(\.status) == [.offline, .offline, .offline])

        discovery.servicesChanged(to: [service(here), service(gone)])
        try await wait(for: { status("here") == .reachable }, "it answers")
        try await waitForChecks()
        #expect(status("gone") == .offline)
        #expect(status("unlisted") == .offline)
    }

    @Test func aDeviceThatVanishedIsOfflineAlthoughBonjourStillListsIt() async throws {
        let device = try link("phone")
        network.answering = [service(device)]
        discovery.servicesChanged(to: [service(device)])
        try await wait(for: { status("phone") == .reachable }, "it answers")

        network.answering = []
        try await wait(for: { status("phone") == .offline }, "it stopped answering")
        network.answering = [service(device)]
        try await wait(for: { status("phone") == .reachable }, "it came back")
    }

    @Test func oneLostAnswerChangesNothing() async throws {
        let device = try link("phone")
        network.answering = [service(device)]
        discovery.servicesChanged(to: [service(device)])
        try await wait(for: { status("phone") == .reachable }, "it answers")

        network.lost = 1
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(2))
            #expect(status("phone") == .reachable)
        }
        #expect(network.lost == 0)
    }

    @Test func aGoodbyeCountsAtOnceAndEndsTheChecks() async throws {
        let device = try link("phone")
        network.answering = [service(device)]
        discovery.servicesChanged(to: [service(device)])
        try await wait(for: { status("phone") == .reachable }, "it answers")

        discovery.servicesChanged(to: [])
        #expect(status("phone") == .offline)
        try await Task.sleep(for: .milliseconds(20))
        let asked = network.asked.count
        try await Task.sleep(for: .milliseconds(60))
        #expect(network.asked.count == asked)
        #expect(status("phone") == .offline)
    }

    @Test func aRenamedServiceIsTheSameDevice() async throws {
        let device = try link("phone")
        // The old entry is stale, the new one got another name.
        network.answering = [service(device, suffix: " (2)")]
        discovery.servicesChanged(to: [service(device), service(device, suffix: " (2)")])
        try await wait(for: { status("phone") == .reachable }, "one of the two answers")
    }

    @Test func devicesThatAreNotLinkedAreNeverContacted() async throws {
        let device = try link("phone")
        let stranger = service(named: "0123456789abcdef")
        network.answering = [stranger, service(device)]
        discovery.servicesChanged(to: [stranger, service(device)])
        try await waitForChecks()
        #expect(!network.asked.contains(stranger))
    }

    @Test func manyServicesWithOneNameAreNotAllContacted() async throws {
        let device = try link("phone")
        discovery.servicesChanged(to: Set((2..<50).map { service(device, suffix: " (\($0))") }))
        try await waitForChecks(12)
        #expect(Set(network.asked).count <= 4)
    }

    // MARK: - Linking and removing

    @Test func aDeviceLinkedWhileItIsListedBecomesNearby() async throws {
        let key = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation
        let new = service(named: OrbynxService.name(fingerprint: DeviceIdentity.fingerprint(ofPublicKeyData: key)))
        network.answering = [new]
        discovery.servicesChanged(to: [new])
        #expect(network.asked.isEmpty)

        let details = DeviceDetails(name: "New", model: "Google Pixel 9", operatingSystem: "Android 16", kind: .phone)
        try store.addTrustedDevice(id: "new", details: details, publicKey: key)
        discovery.updateChecks() // `run` calls it when the store changes.
        try await wait(for: { status("new") == .reachable }, "it was listed all along")
    }

    @Test func aRemovedDeviceIsNotCheckedAnyMore() async throws {
        let device = try link("phone")
        network.answering = [service(device)]
        discovery.servicesChanged(to: [service(device)])
        try await wait(for: { status("phone") == .reachable }, "it answers")

        try store.revoke(deviceId: "phone")
        discovery.updateChecks()
        #expect(discovery.devices.isEmpty)
        try await Task.sleep(for: .milliseconds(20))
        let asked = network.asked.count
        try await Task.sleep(for: .milliseconds(60))
        #expect(network.asked.count == asked)
    }

    // MARK: - Last seen

    @Test func lastSeenIsWhenItWasLinkedUntilItAnswers() async throws {
        let device = try link("phone")
        #expect(discovery.devices.first?.lastSeenAt == Self.linkedAt)
        network.answering = [service(device)]
        discovery.servicesChanged(to: [service(device)])
        try await wait(for: { status("phone") == .reachable }, "it answers")
        discovery.servicesChanged(to: [])
        #expect(discovery.devices.first?.lastSeenAt == Self.seenAt)
        // Someone could have copied the name, so the store is not told.
        #expect(store.devices.first?.lastConnectedAt == nil)
    }

    // MARK: - The check itself

    @Test func aCheckNeedsSomethingThatAcceptsConnections() async throws {
        let listener = try TCPListener(port: 0, localLinkOnly: false)
        let port = try await listener.start()
        let endpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: try #require(NWEndpoint.Port(rawValue: port)))
        #expect(await DeviceDiscovery.acceptsConnection(endpoint))
        listener.stop()
        for _ in 0..<100 {
            if await !DeviceDiscovery.acceptsConnection(endpoint) { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("a stopped listener still accepts connections")
    }
}
