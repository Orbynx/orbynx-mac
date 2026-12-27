import OrbynxProtocol
import SwiftUI

/// The Calls page of one linked device: the calls that go on now, and below
/// them the history and the contacts next to each other.
struct CallsView: View {
    let device: LinkedDevice
    let browser: CallBrowser
    let line: PhoneLine
    /// For writing to someone.
    let messages: MessageSource

    @State private var appeared = false
    @State private var newMessage: NewMessage?
    @State private var showsAudioHelp = false
    /// The phone is connected, but said nothing about calls.
    @State private var isOutdated = false

    private var isConnected: Bool { device.status == .connected }
    private var canText: Bool { messages.state(device.id)?.access == true }
    private var history: PagedList<CallRecord> { browser.history.all }

    var body: some View {
        ZStack {
            if let problem {
                PageMessage(symbol: problem.symbol, title: problem.title, detail: problem.detail, onTryAgain: problem.canRetry ? { browser.history.all.reload() } : nil)
                    .transition(.opacity)
            } else if history.status == .loaded || !line.calls.isEmpty {
                page.transition(.opacity)
            } else {
                ProgressView().controlSize(.large).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: history.status)
        .animation(.easeOut(duration: 0.22), value: isOutdated)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { appeared = true }
        .onChange(of: CallBrowser.PhoneState(access: line.access, history: line.history), initial: true) { browser.update($1) }
        .task(id: isConnected && line.access == nil) {
            isOutdated = false
            guard isConnected, line.access == nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { isOutdated = true }
        }
        .sheet(item: $newMessage) { message in
            NewMessageView(message: message, deviceName: device.name, isReady: canText) { _ in newMessage = nil }
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 18) {
            header.entrance(appeared, delay: 0)
            if let notice = line.notice {
                CallNotice(notice: notice) { line.hideNotice() }
                    .cardStyle(cornerRadius: 16)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
            if let main = line.main {
                LiveCallCard(line: line, main: main, canText: canText)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
            HStack(spacing: 16) {
                CallHistoryPane(browser: browser, actions: actions)
                CallContactsPane(browser: browser, actions: actions)
            }
            .entrance(appeared, delay: 0.05)
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 24)
        .animation(.smooth(duration: 0.32), value: line.main == nil)
        .animation(.smooth(duration: 0.25), value: line.notice)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Calls")
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.ink)
                Text(verbatim: browser.isReady ? "You talk through \(device.name) or its headset." : "\(device.name) isn't connected. These are the last known calls.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if browser.isReady, !line.allowsAudio {
                Button { showsAudioHelp = true } label: { Label("Set Up Call Audio", systemImage: "headphones") }
                    .buttonStyle(SecondaryButtonStyle())
                    .popover(isPresented: $showsAudioHelp, arrowEdge: .bottom) { CallAudioHelp() }
            }
        }
    }

    private var actions: CallActions {
        CallActions(
            onCall: browser.isReady ? { [line] number, name in line.place(number, name: name) } : nil,
            onText: canText ? { number, name in
                guard let number = SendTextRequest.number(from: number) else { return }
                newMessage = NewMessage(deviceId: device.id, source: messages, to: .init(number: number, name: name))
            } : nil
        )
    }

    private struct Problem {
        let symbol: String
        let title: String
        let detail: String
        var canRetry = false
    }

    /// Why there is nothing to show.
    private var problem: Problem? {
        if case .failed(let error) = history.status {
            switch error {
            case .noAccess:
                return Problem(
                    symbol: "lock", title: "\(device.name) doesn't share its calls yet",
                    detail: "On the phone, open Orbynx, tap this Mac and choose Allow Calls. They appear here right away."
                )
            case .offline: break
            default:
                // A call that goes on matters more than the history.
                guard line.calls.isEmpty else { return nil }
                return Problem(
                    symbol: "exclamationmark.triangle", title: "The calls could not be loaded",
                    detail: error == .timedOut ? "The phone took too long to answer." : "The phone can't read its calls right now. Try again in a moment.",
                    canRetry: browser.isReady
                )
            }
        }
        // What was loaded before stays visible.
        guard history.status != .loaded else { return nil }
        if !isConnected {
            return Problem(
                symbol: "wifi.slash", title: "\(device.name) isn't connected",
                detail: "The calls appear once the phone connects. This Mac doesn't save them."
            )
        }
        if isOutdated {
            return Problem(symbol: "arrow.down.app", title: "Update Orbynx on \(device.name)", detail: "The app on the phone doesn't know calls yet.")
        }
        return nil
    }
}
