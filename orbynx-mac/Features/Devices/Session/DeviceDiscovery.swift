import Foundation
import Network
import Observation

/// Finds linked devices on the local network with Bonjour. This Mac does not
/// announce itself: devices never look for it.
///
/// **An endpoint is a hint, never trust.** Anyone can advertise a linked
/// device's name, and a device that vanished without a goodbye (Wi-Fi lost, app
/// killed) can stay listed for a long time. Only the Noise handshake in
/// `DeviceConnections` proves who answers.
@Observable
final class DeviceDiscovery {
    /// macOS does not let the app use the local network.
    private(set) var isBlocked = false

    /// What Bonjour lists now, by the name the device chose.
    private var services: [String: Set<NWEndpoint>] = [:]
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private let store: TrustedDeviceStore

    /// How long to wait before trying again after Bonjour failed.
    private static let retryDelay = Duration.seconds(10)
    /// More endpoints than this under one name are ignored. Only a second
    /// network, a renamed duplicate or an impostor shares a name.
    private static let maxEndpoints = 4

    init(store: TrustedDeviceStore) {
        self.store = store
    }

    /// Where a linked device might be. Names of other devices are never used.
    func endpoints(of device: LinkedDevice) -> Set<NWEndpoint> {
        services[OrbynxService.name(fingerprint: device.fingerprint)] ?? []
    }

    /// Searches until the task is cancelled. Does nothing
    /// while no device is linked, so macOS does not ask for network access
    /// before the user needs it.
    func run() async {
        defer { stop() }
        for await devices in Observations({ [store] in store.devices }) {
            if Task.isCancelled { return }
            if devices.isEmpty { stop() } else if browser == nil { browse() }
        }
    }

    /// Bonjour's current list. Internal for tests, which have no Bonjour.
    func servicesChanged(to endpoints: Set<NWEndpoint>) {
        let byName = Dictionary(grouping: endpoints) { endpoint in
            guard case .service(let name, _, _, _) = endpoint else { return "" }
            return OrbynxService.originalName(name)
        }
        // Sorted, so that the same list always gives the same endpoints.
        services = byName.mapValues { Set($0.sorted { "\($0)" < "\($1)" }.prefix(Self.maxEndpoints)) }
    }

    // MARK: - Bonjour

    private func stop() {
        browser?.cancel()
        browser = nil
        isBlocked = false
        servicesChanged(to: [])
    }

    private func browse() {
        let browser = NWBrowser(for: .bonjour(type: OrbynxService.type, domain: nil), using: .tcp)
        // A cancelled browser may still report something: ignore it.
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                self.servicesChanged(to: Set(results.map(\.endpoint)))
            }
        }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                self.browserChanged(to: state)
            }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    private func browserChanged(to state: NWBrowser.State) {
        switch state {
        case .waiting(let error):
            // It goes on by itself once the user allows it.
            if case .dns(let code) = error { isBlocked = Int(code) == kDNSServiceErr_PolicyDenied }
        case .ready:
            isBlocked = false
        case .failed:
            servicesChanged(to: [])
            let failed = browser
            Task { [weak self] in
                try? await Task.sleep(for: Self.retryDelay)
                guard let self, let failed, self.browser === failed else { return }
                self.browse()
            }
        default:
            break
        }
    }
}
