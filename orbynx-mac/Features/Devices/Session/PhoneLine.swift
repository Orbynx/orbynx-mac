import Foundation
import Observation
import OrbynxProtocol

/// The calls that one phone has now, and what this Mac's user does with them.
/// Their sound stays on the phone and its headset: Android gives it to no app.
///
/// Private to the phone's user: everything stays in memory, is never logged,
/// and is gone with the connection.
@Observable
final class PhoneLine {
    struct Call: Equatable, Identifiable {
        let id: String
        /// `nil` if the caller hides it.
        let number: String?
        let name: String?
        let state: PhoneCall.State
        /// When it was answered. `nil` if it wasn't, or if the phone can't tell.
        let since: Date?
        /// What the phone can do with it now.
        let actions: Set<CallAction>

        var isRinging: Bool { state == .ringing }
        /// Where a text to the caller would go.
        var textNumber: String? { number.flatMap(SendTextRequest.number(from:)) }
    }

    /// Something to tell the user for a moment.
    struct Notice: Equatable, Identifiable {
        let id = UUID()
        let text: String
        let isProblem: Bool
    }

    /// Whether the phone's user allows it. `nil` while the phone isn't
    /// connected, and for a phone app that doesn't know calls. Then nothing
    /// about them may be asked.
    private(set) var access: Bool?
    /// The oldest first. Also one that the phone was asked to make just now.
    private(set) var calls: [Call] = []
    /// `nil` without a call, and if the phone doesn't let Orbynx change it.
    private(set) var audio: CallAudio?
    /// Whether Orbynx may mute calls there and choose the microphone.
    private(set) var allowsAudio = false
    /// Another one after each change of the history.
    private(set) var history: Int32 = 0
    /// What the phone was asked to do with a call, and has not done yet.
    private(set) var pending: [Call.ID: CallAction] = [:]
    /// The device that the phone is switching to.
    private(set) var switchingTo: CallAudio.Device.ID?
    private(set) var notice: Notice?

    @ObservationIgnored private var session: DeviceSession?
    /// The call that the phone was asked to make, until it reports one.
    @ObservationIgnored private var placed: Call?
    @ObservationIgnored private var placing: Task<Void, Never>?
    @ObservationIgnored private var hidingNotice: Task<Void, Never>?
    /// What the phone reported last.
    @ObservationIgnored private var reported: [Call] = []
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private let noticeTime: Duration

    /// - Parameters:
    ///   - patience: how long the phone may take to show a call that it was asked to make.
    ///   - noticeTime: how long a notice stays.
    init(patience: Duration = .seconds(10), noticeTime: Duration = .seconds(6)) {
        (self.patience, self.noticeTime) = (patience, noticeTime)
    }

    /// The one that matters most now.
    var main: Call? {
        calls.first(where: \.isRinging) ?? calls.first { $0.state != .holding } ?? calls.first
    }

    // MARK: - From the phone

    func connected(_ session: DeviceSession) {
        self.session = session
    }

    /// Does nothing if a newer session took over already.
    func disconnected(_ session: DeviceSession) {
        guard self.session === session else { return }
        self.session = nil
        forget()
    }

    /// Without a connection, nobody knows whether the calls go on.
    func forget() {
        placing?.cancel()
        (placed, reported) = (nil, [])
        (access, calls, audio, allowsAudio, pending, switchingTo) = (nil, [], nil, false, [:], nil)
    }

    func update(_ state: CallState, now: Date = .now) {
        access = state.access
        allowsAudio = state.access && state.audioAccess
        history = state.history
        audio = state.hasAudio ? state.audio : nil
        if !state.calls.isEmpty { forgetPlaced() }
        let known = Dictionary(reported.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        reported = state.access ? state.calls.map { call in
            var since = call.hasSeconds ? now.addingTimeInterval(-TimeInterval(call.seconds)) : nil
            // The phone counts whole seconds, so the time would jump with each message.
            if let old = known[call.id]?.since, let new = since, abs(old.timeIntervalSince(new)) < 3 { since = old }
            return Call(
                id: call.id, number: call.numberOrNil, name: call.nameOrNil,
                state: [.ringing, .dialing, .holding].contains(call.state) ? call.state : .active,
                since: since, actions: Set(call.actions)
            )
        } : []
        // It did something, so the buttons work again.
        pending = pending.filter { id, action in reported.contains { $0.id == id && $0 == known[id] && $0.actions.contains(action) } }
        show()
    }

    private func show() {
        let shown = reported + [placed].compactMap(\.self)
        if calls != shown { calls = shown }
    }

    private func forgetPlaced() {
        placing?.cancel()
        placed = nil
    }

    // MARK: - From the user

    /// Has the phone call someone. Does nothing while it is about to.
    ///
    /// - Parameter number: as written in the history or the contacts.
    func place(_ number: String, name: String? = nil) {
        guard placed == nil else { return }
        guard let dialed = SendTextRequest.number(from: number) else { return say("\(number) can't be called from here.") }
        guard let session, access == true else { return say(CallError.offline.localizedDescription) }
        placed = Call(id: "placed-\(UUID())", number: number, name: name, state: .dialing, since: nil, actions: [])
        show()
        placing = Task {
            do throws(CallError) {
                try await session.placeCall(to: dialed)
                try? await Task.sleep(for: patience)
                guard !Task.isCancelled else { return }
                say("The phone shows no call. It may be asking which SIM card to use.")
            } catch {
                guard !Task.isCancelled else { return }
                say("The phone could not make the call. \(error.localizedDescription)")
            }
            placed = nil
            show()
        }
    }

    /// Does nothing if the phone can't do it now, or is doing something with the call already.
    func perform(_ action: CallAction, on id: Call.ID) {
        Task { await ask(action, on: id) }
    }

    /// Declines a call, and has the phone send the caller a text.
    func decline(_ id: Call.ID, saying text: String) {
        guard let session, let call = calls.first(where: { $0.id == id }), let number = call.textNumber else { return }
        Task {
            // Someone who gave up meanwhile should still get it.
            guard await ask(.decline, on: id) else { return }
            let name = call.name ?? number
            do throws(TextSendError) {
                _ = try await session.send(text, to: number)
                say("Message sent to \(name)", isProblem: false)
            } catch {
                say("\(error.isCertain ? "The message to \(name) was not sent." : "The message to \(name) may not have been sent.") \(error.localizedDescription)")
            }
        }
    }

    /// Whether the caller hears nothing.
    func setMuted(_ muted: Bool) {
        guard let session, audio != nil else { return }
        audio?.muted = muted
        Task {
            do throws(CallError) { try await session.setCallMuted(muted) } catch {
                // Pressed again meanwhile, or the call is over.
                if audio?.muted == muted { audio?.muted = !muted }
                say(error.localizedDescription)
            }
        }
    }

    /// Moves the sound of the calls to something else: its microphone and its speaker.
    func use(_ device: CallAudio.Device.ID) {
        guard let session, let audio, audio.device != device, switchingTo == nil else { return }
        switchingTo = device
        Task {
            do throws(CallError) { try await session.useCallDevice(device) } catch {
                if access != nil { say("The phone could not switch. \(error.localizedDescription)") }
            }
            if switchingTo == device { switchingTo = nil }
        }
    }

    func hideNotice() {
        hidingNotice?.cancel()
        notice = nil
    }

    /// - Returns: whether the call is no longer as it was.
    @discardableResult
    private func ask(_ action: CallAction, on id: Call.ID) async -> Bool {
        guard let session, pending[id] == nil, calls.contains(where: { $0.id == id && $0.actions.contains(action) }) else { return false }
        pending[id] = action
        do throws(CallError) {
            try await session.control(call: id, action)
            // The new state of the call clears it. If none comes, the user can try again.
            Task {
                try? await Task.sleep(for: .seconds(4))
                if pending[id] == action { pending[id] = nil }
            }
            return true
        } catch {
            pending[id] = nil
            if error != .gone { say(error.localizedDescription) }
            return error == .gone
        }
    }

    private func say(_ text: String, isProblem: Bool = true) {
        let new = Notice(text: text, isProblem: isProblem)
        notice = new
        hidingNotice?.cancel()
        hidingNotice = Task {
            try? await Task.sleep(for: noticeTime)
            if !Task.isCancelled { notice = nil }
        }
    }
}
