import Foundation

/// Lifecycle of a QR-based pairing session.
///
/// The Mac creates the session and shows a QR code; the Android app scans
/// it and connects. Normal flow:
///
///     waitingForDevice → exchangingKeys → verifying → approved → paired
///
/// A session starts in `waitingForDevice`: it is only created once the
/// listener endpoint is known, so the QR code can be shown immediately.
///
/// Any state that is not completed may move to `expired` or `failed`. `paired`,
/// `expired` and `failed` are completed (`isCompleted`): a session can never be reused once
/// it reaches one of them.
nonisolated enum PairingState: String, Equatable, Hashable, Sendable, CaseIterable {
    /// Session created and QR code shown; waiting for the Android device to
    /// connect. Initial state.
    case waitingForDevice
    /// A device finished the secure handshake and named this session; its
    /// details are being checked.
    case exchangingKeys
    /// Both screens show the verification code; waiting for this Mac's user.
    case verifying
    /// This Mac's user said the codes match; waiting for the phone.
    case approved
    /// Both users approved and the device is stored. Completed.
    case paired
    /// Session timed out before completing. Completed.
    case expired
    /// Pairing was aborted or rejected. Completed.
    case failed

    /// `true` once the session is finished and must not be used again.
    var isCompleted: Bool {
        switch self {
        case .paired, .expired, .failed: true
        case .waitingForDevice, .exchangingKeys, .verifying, .approved: false
        }
    }

    /// Whether moving from `self` to `next` is a legal transition.
    func canTransition(to next: PairingState) -> Bool {
        if isCompleted { return false }
        switch (self, next) {
        case (_, .expired), (_, .failed):
            return true
        case (.waitingForDevice, .exchangingKeys),
             (.exchangingKeys, .verifying),
             (.verifying, .approved),
             (.approved, .paired):
            return true
        default:
            return false
        }
    }
}
