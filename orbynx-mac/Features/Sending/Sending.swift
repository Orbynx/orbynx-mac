import Foundation
import Observation
import OrbynxProtocol

/// What the send box needs from the connected phones.
struct OfferSource {
    var devices: () -> [LinkedDevice]
    /// The session of a device that can take files now. Observed.
    var session: (_ deviceId: String) -> UUID?
    var offer: (OfferedFiles, _ deviceId: String) async -> OfferEnd
}

/// Files that are on their way to one phone.
///
/// The phone collects them, so after a lost connection it goes on where it
/// was. `SendBox` decides when it runs.
@Observable
final class Sending: Identifiable {
    enum State: Equatable {
        /// For the phone, or for the files before these.
        case waiting
        /// Looks through folders.
        case preparing
        /// The phone hasn't asked for a file yet: its user may have to allow it.
        case offered
        case sending
        /// The phone saved them, but not those that couldn't be read.
        case finished(skipped: Int)
        case declined
        case stopped
        case failed(Failure)

        var isOver: Bool {
            switch self {
            case .waiting, .preparing, .offered, .sending: false
            case .finished, .declined, .stopped, .failed: true
            }
        }
    }

    enum Failure: Equatable {
        /// Folders without files.
        case empty
        case tooMany
        case noSpace
        /// The phone couldn't save them.
        case phone
        /// The connection ended again and again without anything arriving.
        case connection
        /// None of the files could be read.
        case unreadable
    }

    let id = UUID()
    let files: [BoxFile]
    let deviceId: String
    let deviceName: String
    let deviceKind: LinkedDevice.Kind

    private(set) var state = State.waiting
    private(set) var sent: Int64 = 0
    /// `nil` until folders were looked through.
    private(set) var total: Int64?
    private(set) var filesDone = 0
    /// `nil` until folders were looked through.
    private(set) var fileCount: Int?
    /// Bytes per second. `nil` until it can be told.
    private(set) var speed: Double?

    @ObservationIgnored private var samples: [(time: ContinuousClock.Instant, bytes: Int64)] = []

    init(files: [BoxFile], to device: LinkedDevice) {
        self.files = files
        (deviceId, deviceName, deviceKind) = (device.id, device.name, device.kind)
    }

    /// From 0 to 1. `nil` if it can't be told.
    var progress: Double? {
        if case .finished = state { return 1 }
        guard let total, total > 0 else { return nil }
        return min(1, max(0, Double(sent) / Double(total)))
    }

    var secondsLeft: Double? {
        guard state == .sending, let total, let speed, speed > 0 else { return nil }
        return Double(max(0, total - sent)) / speed
    }

    /// Sends the files, and returns when that is over. Cancel the task to stop
    /// it. Call it once.
    ///
    /// - Parameter isNext: whether those before these are done. Observed.
    func run(from source: OfferSource, isNext: @escaping () -> Bool, tick: Duration = .milliseconds(200)) async {
        state = .preparing
        let outgoing: OutgoingFiles
        do {
            outgoing = try await .find(in: files)
        } catch {
            if !Task.isCancelled { state = .failed((error as? OutgoingFiles.Failure) == .tooMany ? .tooMany : .empty) }
            return
        }
        (total, fileCount) = (outgoing.progress.total, outgoing.items.count)
        let offer = outgoing.offered(as: FileOffer.randomId(), title: files[0].name)
        var lastSession: UUID?
        var idleSessions = 0
        while !Task.isCancelled {
            state = .waiting
            guard let session = await nextSession(after: lastSession, source, isNext) else { return }
            lastSession = session
            let before = outgoing.progress.sent
            // The phone doesn't ask its user again for the same offer.
            state = outgoing.progress.isAccepted ? .sending : .offered
            let ticker = Task {
                while !Task.isCancelled {
                    refresh(outgoing.progress)
                    try? await Task.sleep(for: tick)
                }
            }
            let end = await source.offer(offer, deviceId)
            ticker.cancel()
            guard !Task.isCancelled else { return }
            refresh(outgoing.progress)
            (samples, speed) = ([], nil)
            switch end {
            case .complete(let skipped):
                // The phone can say any number.
                let skipped = min(skipped, outgoing.items.count)
                state = skipped == outgoing.items.count ? .failed(.unreadable) : .finished(skipped: skipped)
            case .declined: state = .declined
            case .stopped, .withdrawn: state = .stopped
            case .noSpace: state = .failed(.noSpace)
            case .failed: state = .failed(.phone)
            case .disconnected, .offline:
                idleSessions = outgoing.progress.sent > before ? 0 : idleSessions + 1
                if idleSessions < Self.maxIdleSessions { continue }
                state = .failed(.connection)
            }
            return
        }
    }

    /// A phone that ends the session each time it is asked would never stop otherwise.
    private static let maxIdleSessions = 3

    /// Waits until the phone is there and it is the turn of these files.
    ///
    /// - Returns: `nil` if the task was cancelled.
    private func nextSession(after last: UUID?, _ source: OfferSource, _ isNext: @escaping () -> Bool) async -> UUID? {
        let deviceId = deviceId
        for await session in Observations({ isNext() ? source.session(deviceId) : nil }) {
            if let session, session != last { return session }
        }
        return nil
    }

    /// Not after each part, which would draw the box hundreds of times each second.
    private func refresh(_ progress: OutgoingFiles.Progress, now: ContinuousClock.Instant = .now) {
        if sent != progress.sent { sent = progress.sent }
        if total != progress.total { total = progress.total }
        if filesDone != progress.filesDone { filesDone = progress.filesDone }
        if progress.isAccepted, state == .offered { state = .sending }
        guard state == .sending else { return }
        samples.append((now, progress.sent))
        // At least two, however long ago.
        while samples.count > 2, samples[1].time.duration(to: now) > .seconds(3) { samples.removeFirst() }
        let time = samples[0].time.duration(to: now).timeInterval
        if time >= 0.5 { speed = max(0, Double(progress.sent - samples[0].bytes) / time) }
    }
}
