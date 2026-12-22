import Foundation
import OrbynxNoise

extension DeviceIdentityManager {
    /// This Mac's identity, in the form the Noise library uses.
    nonisolated func noiseIdentity() throws(DeviceIdentityError) -> OrbynxNoise.DeviceIdentity {
        let privateKey = try getPrivateKeyBytes()
        let publicKey = try loadOrCreateIdentity().publicKeyData
        guard let identity = try? OrbynxNoise.DeviceIdentity.fromPrivateKey(
            privateKey: privateKey, config: defaultNoiseConfig()
        ), identity.publicKey() == publicKey // both libraries must agree on the public key
        else { throw .invalidKeyData }
        return identity
    }
}
