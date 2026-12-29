import AppKit
import Foundation
import Observation
import OrbynxProtocol

/// The files that phones send to this Mac, from all of them. It takes them
/// without a question, because both users approved the link, and saves them
/// where downloads go. It needs no window.
///
/// Names are private: nothing here is saved or logged.
@Observable
final class ReceivedFiles {
    /// The oldest first. Those that are over stay until the user has seen them.
    private(set) var groups: [IncomingFiles] = []

    /// They arrived, or something went wrong that this Mac's user didn't choose.
    @ObservationIgnored var onEnd: (IncomingFiles) -> Void = { _ in }
    /// Files are coming. `onEnd` follows.
    @ObservationIgnored var onStart: () -> Void = {}

    @ObservationIgnored private var source: IncomingSource?
    /// How the last offer of each phone ended. The answer can get lost, and the
    /// phone then offers the same files again.
    @ObservationIgnored private var ends: [String: OfferEnded] = [:]
    @ObservationIgnored private let location: DownloadLocation
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private let freeSpace: (URL) -> Int64?
    @ObservationIgnored private let showInFinder: ([URL]) -> Void

    /// - Parameter patience: how long a connected phone may send nothing.
    init(
        location: DownloadLocation = .shared, patience: Duration = .seconds(30),
        freeSpace: @escaping (URL) -> Int64? = IncomingFiles.freeSpace,
        showInFinder: @escaping ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    ) {
        (self.location, self.patience, self.freeSpace, self.showInFinder) = (location, patience, freeSpace, showInFinder)
    }

    /// Before the first offer.
    func use(_ source: IncomingSource) { self.source = source }

    // MARK: - From the phones

    /// - Parameter offer: valid. The same one comes again after a lost connection.
    func offered(_ offer: FileOffer, by device: LinkedDevice) {
        if let end = ends[device.id], end.id == offer.id { return tell(end, to: device.id) }
        let open = groups.filter { $0.deviceId == device.id && !$0.state.isOver }
        if let known = open.first(where: { $0.offerId == offer.id }) { return start(known) }
        // A phone has one open offer.
        for group in open { group.stop(as: .failed(.withdrawn)) }
        let group = IncomingFiles(offer, from: device, to: location, patience: patience, freeSpace: freeSpace)
        groups.append(group)
        onStart()
        start(group)
    }

    /// The phone's user stopped it. Files that are complete stay.
    func withdrawn(_ offer: Int64, by deviceId: String) {
        groups.first { $0.deviceId == deviceId && $0.offerId == offer }?.stop(as: .failed(.withdrawn))
    }

    private func start(_ group: IncomingFiles) {
        guard let source else { return }
        group.start(from: source) { [weak self, weak group] end in
            guard let self, let group else { return }
            tell(end, to: group.deviceId)
                onEnd(group)
        }
    }

    private func tell(_ end: OfferEnded, to deviceId: String) {
        ends[deviceId] = end
        source?.end(deviceId, end)
    }

    // MARK: - What the user does

    /// Stops it if it isn't over, and takes it off the list. Files that are complete stay.
    func remove(_ group: IncomingFiles) {
        if !group.state.isOver {
            group.stop()
            tell(OfferEnded(id: group.offerId, reason: .stopped), to: group.deviceId)
        }
        groups.removeAll { $0.id == group.id }
    }

    /// The user has seen what became of them.
    func removeFinished() {
        groups.removeAll { if case .finished = $0.state { true } else { false } }
    }

    /// - Returns: `false` if they are no longer there.
    @discardableResult
    func reveal(_ group: IncomingFiles) -> Bool {
        let urls = group.saved.filter(\.exists).map(\.url)
        if !urls.isEmpty { showInFinder(urls) }
        return !urls.isEmpty
    }

    // MARK: - Around it

    /// The device was removed.
    func forget(_ deviceId: String) {
        for group in groups where group.deviceId == deviceId { remove(group) }
        ends[deviceId] = nil
    }

    /// The app quits: deletes everything that is not complete.
    func discardUnfinished() {
        for group in groups { group.discardNow() }
    }

    /// Of all that arrive now together, from 0 to 1. `nil` if there are none.
    var progress: Double? {
        let open = groups.filter { $0.state == .loading }
        let total = open.reduce(0.0) { $0 + Double($1.total) }
        return total > 0 ? min(1, open.reduce(0.0) { $0 + Double($1.received) } / total) : nil
    }
}
