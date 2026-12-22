import Foundation
import Network
import Observation

/// Finds linked devices on the local network. The only source of a device's
/// status. This Mac does not announce itself: devices never look for it.
///
/// - Bonjour says which names are on the network. A device that vanished
///   without a goodbye (Wi-Fi lost, app killed) can stay listed for a long
///   time, so a device is `reachable` only while it also answers.
/// - **A status is a hint, never trust.** Anyone can advertise a linked
///   device's name. Only the Noise handshake proves who answers.
/// - Names of devices that are not linked are ignored, and never contacted.
@Observable
final class DeviceDiscovery {
    /// macOS does not let the app use the local network.
    private(set) var isBlocked = false

    /// Linked devices that answered the last check, by id.
    private var reachable: Set<String> = []
    /// When each device last answered. Not observed: it is only shown once a
    /// device is no longer reachable, and that change is.
    @ObservationIgnored private var lastSeen: [String: Date] = [:]

    /// What Bonjour lists now, by the name the device chose.
    @ObservationIgnored private var services: [String: Set<NWEndpoint>] = [:]
    /// The running check of each listed device, by id.
    @ObservationIgnored private var checks: [String: Check] = [:]
    @ObservationIgnored private var browser: NWBrowser?

    @ObservationIgnored private let store: TrustedDeviceStore
    @ObservationIgnored private let checkInterval: Duration
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let answers: (NWEndpoint) async -> Bool

    private struct Check {
        let endpoints: Set<NWEndpoint>
        let task: Task<Void, Never>
    }

    /// How long to wait before trying again after Bonjour failed.
    private static let retryDelay = Duration.seconds(10)
    /// More devices than this under one name are not contacted. Only a
    /// renamed duplicate or an impostor shares a name.
    private static let maxEndpoints = 4

    /// - Parameter answers: whether something accepts a connection at an endpoint.
    init(
        store: TrustedDeviceStore,
        checkInterval: Duration = .seconds(20),
        now: @escaping () -> Date = Date.init,
        answers: @escaping (NWEndpoint) async -> Bool = DeviceDiscovery.acceptsConnection
    ) {
        self.store = store
        self.checkInterval = checkInterval
        self.now = now
        self.answers = answers
    }

    /// Every linked device with its live status, for the views.
    var devices: [LinkedDevice] {
        store.devices.map { device in
            var device = device
            device.status = reachable.contains(device.id) ? .reachable : .offline
            device.lastSeenAt = [device.lastSeenAt, lastSeen[device.id]].compactMap(\.self).max()
            return device
        }
    }

    /// Searches until the task is cancelled. Does nothing
    /// while no device is linked, so macOS does not ask for network access
    /// before the user needs it.
    func run() async {
        defer { stop() }
        for await devices in Observations({ [store] in store.devices }) {
            if Task.isCancelled { return }
            if devices.isEmpty { stop() } else if browser == nil { browse() }
            updateChecks()
        }
    }

    /// Bonjour's current list. Internal for tests, which have no Bonjour.
    func servicesChanged(to endpoints: Set<NWEndpoint>) {
        services = Dictionary(grouping: endpoints) { endpoint in
            guard case .service(let name, _, _, _) = endpoint else { return "" }
            return OrbynxService.originalName(name)
        }.mapValues(Set.init)
        updateChecks()
    }

    /// The default check: opens a TCP connection and closes it. Nothing is sent.
    static func acceptsConnection(_ endpoint: NWEndpoint) async -> Bool {
        let connection = TCPConnection(to: endpoint)
        defer { connection.close() }
        return (try? await connection.start(timeout: .seconds(5))) != nil
    }

    // MARK: - Checks

    /// Runs one check for each linked device that Bonjour lists.
    /// Call it after the store or the list changed.
    func updateChecks() {
        var listed: [String: Set<NWEndpoint>] = [:]
        for device in store.devices {
            listed[device.id] = services[OrbynxService.name(fingerprint: device.fingerprint)]
        }
        for (id, check) in checks where listed[id] != check.endpoints {
            check.task.cancel()
            checks[id] = nil
        }
        reachable.formIntersection(listed.keys)
        for (id, endpoints) in listed where checks[id] == nil {
            checks[id] = Check(endpoints: endpoints, task: Task { [weak self, checkInterval] in
                while !Task.isCancelled {
                    await self?.check(id, at: endpoints)
                    try? await Task.sleep(for: checkInterval)
                }
            })
        }
    }

    private func check(_ id: String, at endpoints: Set<NWEndpoint>) async {
        var answered = await anyAnswers(endpoints)
        // One lost answer is common on Wi-Fi. Ask again before giving up.
        if !answered, reachable.contains(id), !Task.isCancelled { answered = await anyAnswers(endpoints) }
        // Cancelled: the device left, was removed or has other endpoints now.
        guard !Task.isCancelled else { return }
        if answered {
            lastSeen[id] = now()
            if !reachable.contains(id) { reachable.insert(id) }
        } else {
            if reachable.contains(id) { reachable.remove(id) }
        }
    }

    private func anyAnswers(_ endpoints: Set<NWEndpoint>) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            for endpoint in endpoints.prefix(Self.maxEndpoints) {
                group.addTask { [answers] in await answers(endpoint) }
            }
            for await answered in group where answered {
                group.cancelAll()
                return true
            }
            return false
        }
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
