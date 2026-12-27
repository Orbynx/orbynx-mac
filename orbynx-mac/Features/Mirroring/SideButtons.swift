import Observation
import OrbynxProtocol

/// The buttons on the side of the drawn phone. They work like the real ones:
/// the volume goes on changing while one is held, and the power button opens
/// the power menu then.
@Observable
final class SideButtons {
    enum Button: CaseIterable, Identifiable {
        case volumeUp, volumeDown, power

        var id: Self { self }

        var name: String {
            switch self {
            case .volumeUp: "Volume Up"
            case .volumeDown: "Volume Down"
            case .power: "Power"
            }
        }

        var help: String { self == .power ? "Screen Off or On. Hold for the power menu." : name }
    }

    private(set) var pressed: Button?
    var hovered: Button?
    @ObservationIgnored private var holding: Task<Void, Never>?
    @ObservationIgnored private let holdDelay: Duration
    @ObservationIgnored private let repeatDelay: Duration

    init(holdDelay: Duration = .milliseconds(600), repeatDelay: Duration = .milliseconds(140)) {
        (self.holdDelay, self.repeatDelay) = (holdDelay, repeatDelay)
    }

    /// Does nothing while one is pressed already.
    func press(_ button: Button, send: @escaping (PressKey.Key) -> Void) {
        guard pressed == nil else { return }
        pressed = button
        switch button {
        case .volumeUp: hold(.volumeUp, send)
        case .volumeDown: hold(.volumeDown, send)
        case .power:
            holding = Task { [weak self, holdDelay] in
                try? await Task.sleep(for: holdDelay)
                guard !Task.isCancelled else { return }
                self?.holding = nil
                send(.powerMenu)
            }
        }
    }

    /// - Parameter send: gets the short press of the power button.
    func release(send: (PressKey.Key) -> Void) {
        let isShort = holding != nil
        if pressed == .power, isShort { send(.power) }
        holding?.cancel()
        (holding, pressed) = (nil, nil)
    }

    private func hold(_ key: PressKey.Key, _ send: @escaping (PressKey.Key) -> Void) {
        send(key)
        holding = Task { [holdDelay, repeatDelay] in
            try? await Task.sleep(for: holdDelay)
            while !Task.isCancelled {
                send(key)
                try? await Task.sleep(for: repeatDelay)
            }
        }
    }
}
