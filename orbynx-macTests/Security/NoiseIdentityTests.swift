import Foundation
import OrbynxNoise
import Testing
@testable import orbynx_mac

@Suite("NoiseIdentity")
final class NoiseIdentityTests {
    let store = KeychainStore(service: "com.orbynx.tests.\(UUID().uuidString)")
    let account = DeviceIdentityManager.privateKeyAccount

    deinit { try? store.delete(account: account) }

    @Test func noiseUsesTheStoredIdentity() throws {
        let manager = DeviceIdentityManager(store: store)
        let bytes = try manager.getPrivateKeyBytes()
        #expect(bytes.count == 32)
        #expect(try store.load(account: account) == bytes)
        #expect(try manager.noiseIdentity().publicKey() == manager.loadOrCreateIdentity().publicKeyData)
    }
}
