import SwiftUI

/// The Messages page of one linked device: its conversations on the left, and
/// the open one on the right.
struct MessagesView: View {
    let device: LinkedDevice
    let browser: MessageBrowser
    let source: MessageSource
    /// Whether the window is in front, so that the user sees what arrives.
    let isInFront: Bool

    @State private var appeared = false
    /// The dialog for a new message.
    @State private var newMessage: NewMessage?
    /// The phone is connected, but said nothing about its texts.
    @State private var isOutdated = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: DeviceConnections.TextsState? { source.state(device.id) }
    private var isConnected: Bool { device.status == .connected }

    var body: some View {
        ZStack {
            if let problem {
                PageMessage(
                    symbol: problem.symbol, title: problem.title, detail: problem.detail,
                    onTryAgain: problem.canRetry ? { browser.conversations.reload() } : nil
                )
                    .transition(.opacity)
            } else if browser.conversations.status == .loaded {
                page
                    .entrance(appeared, delay: 0)
                    .transition(.opacity)
            } else {
                ProgressView().controlSize(.large).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.22), value: browser.conversations.status)
        .animation(.easeOut(duration: 0.22), value: isOutdated)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            appeared = true
            browser.setVisible(isInFront)
        }
        .onChange(of: isInFront) { browser.setVisible(isInFront) }
        .onDisappear { browser.setVisible(false) }
        .onChange(of: state, initial: true) { browser.update(state) }
        .task(id: isConnected && state == nil) {
            isOutdated = false
            guard isConnected, state == nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { isOutdated = true }
        }
        .sheet(item: $newMessage) { message in
            NewMessageView(message: message, deviceName: device.name, isReady: browser.isReady) { sent in
                newMessage = nil
                if sent.count == 1, let only = sent.first { browser.sent(to: only.number, in: only.conversation) }
            }
        }
    }

    private var page: some View {
        HStack(spacing: 0) {
            ConversationColumn(browser: browser, deviceName: device.name) {
                newMessage = NewMessage(deviceId: device.id, source: source)
            }
            .frame(width: 304)
            Rectangle().fill(Theme.hairline).frame(width: 1)
            ZStack {
                if let thread = browser.thread {
                    ThreadView(thread: thread, isReady: browser.isReady)
                        .id(thread.id)
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 18)))
                } else {
                    PageMessage(
                        symbol: "bubble.left.and.bubble.right", title: "Pick a conversation",
                        detail: "Your texts stay on the phone. This Mac shows them, but never saves them."
                    )
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.smooth(duration: 0.26), value: browser.thread?.id)
        }
    }

    private struct Problem {
        let symbol: String
        let title: String
        let detail: String
        var canRetry = false
    }

    /// Why there is nothing to show.
    private var problem: Problem? {
        if case .failed(let error) = browser.conversations.status {
            switch error {
            case .noAccess:
                return Problem(
                    symbol: "lock", title: "\(device.name) doesn't share its messages yet",
                    detail: "On the phone, open Orbynx, tap this Mac and choose Allow Messages. They appear here right away."
                )
            case .offline: break
            default:
                return Problem(symbol: "exclamationmark.triangle", title: "The messages could not be loaded", detail: Self.detail(of: error), canRetry: browser.isReady)
            }
        }
        // What was loaded before stays visible.
        guard browser.conversations.status != .loaded else { return nil }
        if !isConnected {
            return Problem(
                symbol: "wifi.slash", title: "\(device.name) isn't connected",
                detail: "The messages appear once the phone connects. This Mac doesn't save them."
            )
        }
        if isOutdated {
            return Problem(symbol: "arrow.down.app", title: "Update Orbynx on \(device.name)", detail: "The app on the phone doesn't know messages yet.")
        }
        return nil
    }

    private static func detail(of error: FileListError) -> String {
        switch error {
        case .timedOut: "The phone took too long to answer."
        case .disconnected: "The connection ended before the phone answered."
        default: "The phone can't read its messages right now. Try again in a moment."
        }
    }
}
