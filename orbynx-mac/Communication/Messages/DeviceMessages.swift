import Foundation
import OrbynxProtocol

nonisolated extension DeviceDescription {
    init(id: String, name: String, model: String, os: String, kind: Kind) {
        self.init()
        (self.id, self.name, self.model, self.os, self.kind) = (id, name, model, os, kind)
    }
}

nonisolated extension PairRequest {
    /// `nil` if it is not written as in the QR code: lowercase only.
    var session: UUID? { UUID(uuidString: sessionID).flatMap { $0.uuidString.lowercased() == sessionID ? $0 : nil } }
}

nonisolated extension PairReject {
    init(reason: Reason) {
        self.init()
        self.reason = reason
    }
}
