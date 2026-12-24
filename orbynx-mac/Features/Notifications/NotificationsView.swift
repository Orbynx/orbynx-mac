import SwiftUI

/// The Notifications page of one linked device: read them, answer them, press
/// their buttons, and clear them.
struct NotificationsView: View {
    let device: LinkedDevice
    let inbox: NotificationInbox

    @State private var appeared = false
    /// Only the first cards rise one after the other, and only once.
    @State private var hasRisen = false
    @State private var app: String?
    @State private var search = ""
    @State private var openStacks: Set<String> = []
    @State private var selected: String?
    @State private var replying: String?
    @State private var isUndoing = false
    @State private var swipe = CardSwipe()
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var isAtTop = true
    @State private var host = HostWindow()
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case list, search }

    private var listAnimation: Animation { reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.82) }

    var body: some View {
        let shown = inbox.notifications.filtered(app: app, search: search)
        // One app fills the page, so there is nothing to stack.
        let rows = shown.rows(open: app.map { openStacks.union([$0]) } ?? openStacks, front: replying)
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                header(shown).padding(.horizontal, 24)
                if !inbox.notifications.isEmpty {
                    AppFilterBar(apps: inbox.notifications.apps, total: inbox.notifications.count, pictures: inbox.pictures, selection: $app)
                }
            }
            .padding(.top, 24)
            .padding(.bottom, 8)
            .entrance(appeared, delay: 0)

            if rows.isEmpty {
                emptyPage.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
            } else {
                list(rows)
            }
        }
        .frame(maxWidth: 900)
        .frame(maxWidth: .infinity)
        .overlay(alignment: .bottom) {
            if let undo = inbox.undo, !undo.ids.isEmpty {
                UndoBar(count: undo.ids.count, onUndo: undoClear)
                    .id(undo.id)
                    .padding(.bottom, 22)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.82), value: inbox.undo?.id)
        .background(WindowReader(host: host))
        .onAppear {
            appeared = true
            focus = .list
            swipe.onClear = { [inbox] in inbox.clear([$0]) }
            swipe.start { [host] in host.window }
        }
        .onDisappear { swipe.stop() }
        .task {
            try? await Task.sleep(for: .seconds(1))
            hasRisen = true
        }
        // The last notification of the chosen app is gone.
        .onChange(of: inbox.notifications.apps.map(\.id)) { _, apps in
            if let app, !apps.contains(app) { withAnimation(listAnimation) { self.app = nil } }
            openStacks.formIntersection(apps)
        }
    }

    // MARK: - Header

    private func header(_ shown: [PhoneNotification]) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Notifications")
                    .font(Theme.display(26))
                    .foregroundStyle(Theme.ink)
                Text(NotificationText.subtitle(
                    count: inbox.notifications.count, shown: shown.count, deviceName: device.name, isConnected: inbox.isConnected
                ))
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryInk)
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.smooth(duration: 0.3), value: shown.count)
                .lineLimit(1)
            }
            Spacer(minLength: 12)
            SearchField(text: $search)
                .focused($focus, equals: .search)
                .onKeyPress(.escape) {
                    search = ""
                    focus = .list
                    return .handled
                }
                .background {
                    Button("Search") { focus = .search }.keyboardShortcut("f", modifiers: .command).hidden()
                }
            let clearable = shown.filter(\.clearable).map(\.id)
            Button(shown.count < inbox.notifications.count ? "Clear \(clearable.count)" : "Clear All") { inbox.clear(clearable) }
                .buttonStyle(SecondaryButtonStyle())
                .background {
                    Button("Clear All") {
                        if isTyping {
                            host.window?.firstResponder?.doCommand(by: #selector(NSResponder.deleteToBeginningOfLine(_:)))
                        } else {
                            inbox.clear(clearable)
                        }
                    }
                    .keyboardShortcut(.backspace, modifiers: .command)
                    .hidden()
                }
                .disabled(clearable.isEmpty || !inbox.isConnected)
                .opacity(clearable.isEmpty || !inbox.isConnected ? 0.5 : 1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - List

    private func list(_ rows: [NotificationRow]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        rowView(row)
                            .modifier(Rise(index: hasRisen ? nil : index, isVisible: appeared))
                            .transition(transition(index))
                            .zIndex(Double(-index)) // Those of a stack come out from under the first.
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 96)
                .animation(listAnimation, value: rows)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 20 } action: { isAtTop = $1 }
            // The list keeps its place when something comes in above. At the top, the new one should be seen.
            .onChange(of: rows.first?.id) {
                if isAtTop { withAnimation(listAnimation) { scrollPosition.scrollTo(edge: .top) } }
            }
            .focusable()
            .focusEffectDisabled()
            .focused($focus, equals: .list)
            // Undo brings back a list that was gone, and the focus with it.
            .onAppear { if focus != .search { focus = .list } }
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                guard !isTyping else { return .ignored }
                move(press.key == .downArrow ? 1 : -1, in: rows)
                if let selected { withAnimation(listAnimation) { scroll.scrollTo(selected) } }
                return .handled
            }
            .onKeyPress(keys: [.return, .space]) { _ in isTyping ? .ignored : openSelectedStack(rows) }
            .onKeyPress(keys: ["r", .backspace, .deleteForward]) { press in
                press.modifiers.isEmpty && !isTyping ? act(on: rows, with: press.key) : .ignored
            }
            .onKeyPress(.escape) {
                guard selected != nil, !isTyping else { return .ignored }
                selected = nil
                return .handled
            }
        }
    }

    @ViewBuilder private func rowView(_ row: NotificationRow) -> some View {
        switch row {
        case .card(let notification, let behind):
            NotificationCard(
                notification: notification, behind: behind,
                icon: inbox.picture(notification.app.icon), avatar: inbox.picture(notification.avatar),
                activity: inbox.activities[notification.id], isArriving: inbox.arrivals.contains(notification.id),
                isConnected: inbox.isConnected, inbox: inbox, isSelected: selected == notification.id,
                isReplying: replying == notification.id,
                onOpenStack: { withAnimation(listAnimation) { _ = openStacks.insert(notification.app.id) } },
                onReplying: { isReplying in
                    withAnimation(listAnimation) { replying = isReplying ? notification.id : nil }
                    if !isReplying { focus = .list }
                },
                onHover: { hovering in
                    if hovering, notification.clearable, inbox.isConnected {
                        swipe.hovered = notification.id
                    } else if swipe.hovered == notification.id {
                        swipe.hovered = nil
                    }
                },
                onSelect: {
                    selected = notification.id
                    focus = .list
                }
            )
            .equatable()
            .movable(by: swipe, id: notification.id)
        case .end(let app, let count):
            HStack(spacing: 8) {
                if self.app == nil {
                    Button("Show Less") { withAnimation(listAnimation) { _ = openStacks.remove(app.id) } }
                }
                Button { inbox.clear(inbox.notifications.filter { $0.app.id == app.id }.map(\.id)) } label: {
                    Text(verbatim: "Clear \(count) from \(app.name)").lineLimit(1)
                }
                .disabled(!inbox.isConnected)
            }
            .buttonStyle(SecondaryButtonStyle(height: 28))
            .padding(.bottom, 8)
        }
    }

    /// New ones drop in from above, cleared ones leave to the right, many of
    /// them in a wave. Undo plays that backwards.
    private func transition(_ index: Int) -> AnyTransition {
        if reduceMotion { return .opacity }
        let isWave = isUndoing || inbox.undo != nil
        // At most 0.5 seconds, wherever the list was scrolled to.
        let delay = isWave ? Double(index % 8) * 0.035 : 0
        let away = AnyTransition.offset(x: 160).combined(with: .opacity)
        let above = AnyTransition.offset(y: -44).combined(with: .scale(scale: 0.97)).combined(with: .opacity)
        return .asymmetric(
            insertion: (isUndoing ? away : above).animation(.spring(response: 0.42, dampingFraction: 0.8).delay(delay)),
            removal: away.animation(.easeIn(duration: 0.2).delay(delay))
        )
    }

    private func undoClear() {
        isUndoing = true
        inbox.undoClear()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            isUndoing = false
        }
    }

    // MARK: - Keyboard

    /// The list gets each key before the reply field in it, which then must have it.
    private var isTyping: Bool { host.window?.firstResponder is NSText }

    private func move(_ step: Int, in rows: [NotificationRow]) {
        let ids = rows.compactMap { $0.notification?.id }
        guard !ids.isEmpty else { return }
        guard let index = ids.firstIndex(where: { $0 == selected }) else { return selected = step > 0 ? ids.first : ids.last }
        selected = ids[min(max(index + step, 0), ids.count - 1)]
    }

    private func openSelectedStack(_ rows: [NotificationRow]) -> KeyPress.Result {
        guard case .card(let notification, let behind) = rows.first(where: { $0.id == selected }), behind > 0 else { return .ignored }
        withAnimation(listAnimation) { _ = openStacks.insert(notification.app.id) }
        return .handled
    }

    private func act(on rows: [NotificationRow], with key: KeyEquivalent) -> KeyPress.Result {
        guard inbox.isConnected, let notification = rows.first(where: { $0.id == selected })?.notification else { return .ignored }
        if key == "r" {
            guard notification.actions.contains(where: { $0.kind == .reply }) else { return .ignored }
            withAnimation(listAnimation) { replying = notification.id }
        } else {
            guard notification.clearable else { return .ignored }
            // The next one is chosen, so that clearing can go on.
            let ids = rows.compactMap { $0.notification?.id }
            let index = ids.firstIndex(of: notification.id) ?? 0
            selected = index + 1 < ids.count ? ids[index + 1] : index > 0 ? ids[index - 1] : nil
            inbox.clear([notification.id])
        }
        return .handled
    }

    // MARK: - Nothing to show

    @ViewBuilder private var emptyPage: some View {
        if !inbox.notifications.isEmpty {
            EmptyMessage(symbol: "magnifyingglass", title: "No matches", message: "No notification has these words in it.")
        } else if inbox.access == false {
            NoticeView(
                title: "\(device.name) doesn't share its notifications",
                message: "On the phone, open Orbynx, tap this Mac and choose Allow Notifications. Then turn on Notification access for Orbynx."
            )
            .frame(maxWidth: 560)
            .padding(24)
        } else if inbox.access == nil, !inbox.isConnected {
            EmptyMessage(symbol: "bell.slash", title: "Not connected", message: "Notifications appear once \(device.name) connects. This Mac doesn't save them.")
        } else if inbox.access == nil {
            WaitingMessage(deviceName: device.name)
        } else {
            AllCaughtUp()
        }
    }
}

// MARK: - Parts

/// Raises the first cards one after the other when the page opens.
private struct Rise: ViewModifier {
    /// `nil` once the page has opened.
    let index: Int?
    let isVisible: Bool

    func body(content: Content) -> some View {
        content.entrance(index == nil || isVisible, delay: Double(min(index ?? 0, 8)) * 0.04)
    }
}

private struct SearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.secondaryInk)
            TextField("Search", text: $text)
                .textFieldStyle(.plain)
                .font(Theme.body)
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 12)
        .frame(width: 180, height: 34)
        .background(Capsule().fill(Theme.surface).strokeBorder(Theme.hairline))
    }
}

/// Takes back what was cleared, as long as the phone doesn't know.
private struct UndoBar: View {
    let count: Int
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(NotificationText.cleared(count))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
            Button(action: onUndo) {
                Text("Undo")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.inkOnWhite)
                    .padding(.horizontal, 16)
                    .frame(height: 32)
                    .background(Capsule().fill(.white))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("z", modifiers: .command)
        }
        .foregroundStyle(.white)
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .frame(height: 48)
        .background(Capsule().fill(Theme.hero).shadow(color: Theme.primary.opacity(0.32), radius: 22, y: 10))
        .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
    }
}

private struct EmptyMessage: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Theme.accent)
                .padding(.bottom, 6)
            Text(title).font(Theme.title).foregroundStyle(Theme.ink)
            Text(message)
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .padding(40)
        .accessibilityElement(children: .combine)
    }
}

/// A phone with an older Orbynx never answers.
private struct WaitingMessage: View {
    let deviceName: String
    @State private var isLate = false

    var body: some View {
        EmptyMessage(
            symbol: "bell", title: isLate ? "No answer yet" : "Asking \(deviceName)…",
            message: isLate ? "Update Orbynx on the phone if this doesn't change." : "Its notifications appear here in a moment."
        )
        .task {
            try? await Task.sleep(for: .seconds(6))
            withAnimation { isLate = true }
        }
    }
}

private struct AllCaughtUp: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                OrbitMark(size: 168, animated: !reduceMotion)
                Image(systemName: "bell.fill")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(Theme.onAccent)
            }
            VStack(spacing: 6) {
                Text("All caught up").font(Theme.display(20)).foregroundStyle(Theme.ink)
                Text("New notifications appear here.").font(Theme.body).foregroundStyle(Theme.secondaryInk)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The window of the page, so that the trackpad of another one is left alone.
/// The window of the page. Not a state of the view, which would know it only
/// after the next update, when the first keys may have come already.
private final class HostWindow {
    weak var window: NSWindow?
}

private struct WindowReader: NSViewRepresentable {
    let host: HostWindow

    private final class ReaderView: NSView {
        var host: HostWindow?
        override func viewDidMoveToWindow() { host?.window = window }
    }

    func makeNSView(context: Context) -> NSView {
        let view = ReaderView()
        view.host = host
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

private extension KeyEquivalent {
    /// What the ⌫ key sends. `.delete` is another character, and never matches it here.
    static let backspace = KeyEquivalent("\u{7F}")
}
