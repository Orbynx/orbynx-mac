import SwiftUI

/// One notification: who, what, and what can be done with it. All text on it
/// comes from other people, so it is shown as it is, without links or styles.
///
/// It gets values instead of reading them from `inbox`, and is compared by them.
/// Otherwise every change of one notification would draw all cards again.
struct NotificationCard: View, Equatable {
    let notification: PhoneNotification
    /// How many more are in the closed stack behind it.
    let behind: Int
    let icon: NotificationPicture?
    let avatar: NotificationPicture?
    let activity: NotificationInbox.Activity?
    /// It is new, and has not glowed yet.
    let isArriving: Bool
    let isConnected: Bool
    /// Only for what the user does.
    let inbox: NotificationInbox
    /// Chosen with the arrow keys.
    let isSelected: Bool
    let isReplying: Bool
    var onOpenStack: () -> Void
    var onReplying: (Bool) -> Void
    var onHover: (Bool) -> Void
    var onSelect: () -> Void

    @State private var hovering = false
    @State private var showsAll = false
    @State private var draft = ""
    @State private var phase = ReplyField.Phase.writing
    /// What was sent, until the phone's chat has it.
    @State private var outgoing: String?
    @State private var shakes = 0
    @State private var glow = 0.0
    @Namespace private var shape
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (first: Self, second: Self) -> Bool {
        first.notification == second.notification && first.behind == second.behind
            && first.icon?.image === second.icon?.image && first.avatar?.image === second.avatar?.image
            && first.activity == second.activity && first.isArriving == second.isArriving && first.isConnected == second.isConnected
            && first.inbox === second.inbox && first.isSelected == second.isSelected && first.isReplying == second.isReplying
    }

    private var reply: PhoneNotification.Action? { notification.actions.first { $0.kind == .reply } }
    private var buttons: [PhoneNotification.Action] { notification.actions.filter { $0.kind == .button } }
    private var hasButtons: Bool { reply != nil || !buttons.isEmpty }
    private var isRaised: Bool { hovering || isSelected || isReplying }
    private var motion: Animation { reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 0.8) }

    var body: some View {
        VStack(spacing: 0) {
            card.zIndex(1)
            if behind > 0 { StackEdge(count: behind, action: onOpenStack).padding(.top, -14) }
        }
        .onHover {
            hovering = $0
            onHover($0)
        }
        .animation(motion, value: isReplying)
        .animation(.easeOut(duration: 0.18), value: isRaised)
        .onAppear(perform: arrive)
        .onChange(of: isArriving) { arrive() }
        .onChange(of: activity) { _, activity in
            if case .failed = activity, !reduceMotion { withAnimation(.linear(duration: 0.4)) { shakes += 1 } }
        }
        .onChange(of: notification.revision) {
            if let outgoing, notification.messages.contains(where: { $0.mine && $0.text == outgoing }) { self.outgoing = nil }
        }
    }

    private var card: some View {
        HStack(alignment: .top, spacing: 14) {
            NotificationIcon(app: notification.app, icon: icon, avatar: avatar)
            VStack(alignment: .leading, spacing: 6) {
                heading
                content
                if case .failed(let error) = activity {
                    Label { Text(error.localizedDescription) } icon: { Image(systemName: "exclamationmark.circle.fill") }
                        .font(Theme.caption)
                        .foregroundStyle(Theme.danger)
                        .padding(.top, 2)
                        .transition(.opacity)
                }
                actions
            }
        }
        .padding(16)
        .overlay(alignment: .bottomTrailing) {
            if !hasButtons { quietButtons.disabled(!isConnected).padding(12) }
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            shape.fill(Theme.raised)
                .overlay {
                    if let tint = icon?.tint?.color {
                        shape.fill(LinearGradient(colors: [tint.opacity(Theme.isDark ? 0.17 : 0.09), .clear], startPoint: .topLeading, endPoint: .init(x: 0.62, y: 1)))
                    }
                }
                .shadow(color: Theme.shadow(isRaised ? 0.10 : 0.04), radius: isRaised ? 18 : 9, y: isRaised ? 9 : 4)
        }
        .overlay {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            shape.strokeBorder(Theme.edge)
            if isSelected { shape.strokeBorder(Theme.primary.opacity(0.6), lineWidth: 1.5) }
            if glow > 0 { shape.strokeBorder(Theme.accent, lineWidth: 2).opacity(glow) }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
            if behind > 0 { onOpenStack() } else { withAnimation(motion) { showsAll.toggle() } }
        }
        .offset(y: isRaised && !reduceMotion ? -2 : 0)
        .modifier(Shake(shakes: Double(shakes)))
        .accessibilityElement(children: isReplying ? .contain : .ignore)
        .accessibilityLabel(NotificationText.summary(of: notification, now: .now))
        .accessibilityValue(behind > 0 ? "\(behind) more from \(notification.app.name)" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityActions {
            if behind > 0 { Button("Show all", action: onOpenStack) }
            if isConnected {
                if reply != nil { Button("Reply") { onReplying(true) } }
                ForEach(buttons) { action in Button(action.title) { press(action) } }
                if notification.clearable { Button("Clear", action: clear) }
                Button("Snooze for 1 hour") { snooze(60) }
            }
        }
    }

    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: notification.title.isEmpty ? notification.app.name : notification.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(showsAll ? 3 : 1)
                .contentTransition(.opacity)
            Spacer(minLength: 8)
            Text(verbatim: notification.app.name)
                .lineLimit(1)
            AgeText(time: notification.time)
        }
        .font(Theme.caption)
        .foregroundStyle(Theme.secondaryInk)
    }

    @ViewBuilder private var content: some View {
        if !notification.messages.isEmpty || outgoing != nil {
            Conversation(
                messages: showsAll || isReplying ? notification.messages : notification.messages.suffix(2), title: notification.title, outgoing: outgoing,
                reduceMotion: reduceMotion
            )
        } else if !notification.text.isEmpty {
            Text(verbatim: notification.text)
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryInk)
                .lineLimit(showsAll ? nil : 3)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.25), value: notification.text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, hasButtons ? 0 : 76)
        }
    }

    @ViewBuilder private var actions: some View {
        if !hasButtons {
            EmptyView()
        } else if isReplying, let reply {
            ReplyField(
                title: notification.title.isEmpty ? notification.app.name : notification.title, choices: reply.choices ?? [],
                text: $draft, phase: phase, isEnabled: isConnected, shape: shape,
                onSend: { send($0, with: reply) }, onCancel: { closeReply() }
            )
            .padding(.top, 6)
            .onAppear { draft = inbox.drafts[notification.id] ?? draft }
            .onDisappear { if phase == .writing { inbox.drafts[notification.id] = draft.isEmpty ? nil : draft } }
        } else {
            HStack(spacing: 8) {
                if reply != nil {
                    Button { onReplying(true) } label: {
                        Label("Reply", systemImage: "arrowshape.turn.up.left.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Theme.subtleSurface)
                                    .strokeBorder(Theme.hairline)
                                    .matchedGeometryEffect(id: "reply", in: shape)
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                ForEach(buttons) { action in
                    Button { press(action) } label: {
                        Text(verbatim: action.title)
                            .lineLimit(1)
                            .opacity(activity == .pressing(action: action.id) ? 0.35 : 1)
                    }
                    .buttonStyle(SecondaryButtonStyle(height: 28))
                    .opacity(isConnected ? 1 : 0.5)
                }
                Spacer(minLength: 0)
                quietButtons
            }
            .frame(height: 28)
            .padding(.top, 6)
            .disabled(!isConnected)
        }
    }

    /// Only under the pointer, because every card has them. They don't exist
    /// before: a menu takes long to make, and new cards would stutter.
    @ViewBuilder private var quietButtons: some View {
        if isRaised {
            HStack(spacing: 8) {
                SnoozeMenu { minutes in snooze(minutes) }
                if notification.clearable {
                    CardButton(symbol: "xmark", label: "Clear", action: clear)
                }
            }
            .transition(.opacity)
        }
    }

    /// Glows once if it is new.
    private func arrive() {
        guard isArriving else { return }
        inbox.hasArrived(notification.id)
        withAnimation(.easeOut(duration: 0.25)) { glow = 1 } completion: { withAnimation(.easeOut(duration: 1.1)) { glow = 0 } }
    }

    private func clear() { inbox.clear([notification.id]) }

    private func snooze(_ minutes: Int) {
        Task { await inbox.snooze(notification, minutes: minutes) }
    }

    private func press(_ action: PhoneNotification.Action) {
        Task { await inbox.press(action, of: notification) }
    }

    private func closeReply() {
        onReplying(false)
    }

    private func send(_ text: String, with action: PhoneNotification.Action) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == .writing, !text.isEmpty else { return }
        draft = text
        withAnimation(motion) {
            phase = .sending
            outgoing = text
        }
        Task {
            let isSent = await inbox.reply(text, with: action, to: notification)
            guard isSent else {
                withAnimation(motion) { (phase, outgoing) = (.writing, nil) }
                return
            }
            draft = ""
            withAnimation(motion) { phase = .sent }
            try? await Task.sleep(for: .milliseconds(700))
            closeReply()
            try? await Task.sleep(for: .milliseconds(400))
            phase = .writing
            // Some apps never add the reply to their notification.
            try? await Task.sleep(for: .seconds(3))
            withAnimation(motion) { outgoing = nil }
        }
    }
}

// MARK: - Parts

/// The last messages of a chat.
private struct Conversation: View {
    let messages: ArraySlice<PhoneNotification.Message>
    let title: String
    let outgoing: String?
    let reduceMotion: Bool

    init(messages: some Collection<PhoneNotification.Message>, title: String, outgoing: String?, reduceMotion: Bool) {
        self.messages = Array(messages)[...]
        (self.title, self.outgoing, self.reduceMotion) = (title, outgoing, reduceMotion)
    }

    private var showsOutgoing: Bool {
        guard let outgoing else { return false }
        return !messages.contains { $0.mine && $0.text == outgoing }
    }

    var body: some View {
        VStack(spacing: 5) {
            ForEach(messages, id: \.self) { message in
                bubble(message.text, sender: message.sender == title ? nil : message.sender, isMine: message.mine)
            }
            if showsOutgoing, let outgoing {
                bubble(outgoing, sender: nil, isMine: true)
                    .transition(reduceMotion ? .opacity : .offset(y: 46).combined(with: .scale(scale: 0.86, anchor: .bottomTrailing)).combined(with: .opacity))
            }
        }
        .padding(.top, 2)
    }

    private func bubble(_ text: String, sender: String?, isMine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let sender, !isMine {
                Text(verbatim: sender).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.accent)
            }
            Text(verbatim: text)
                .font(Theme.body)
                .foregroundStyle(isMine ? Theme.onAccent : Theme.ink)
                .lineLimit(8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            if isMine { shape.fill(Theme.accent) } else { shape.fill(Theme.subtleSurface).strokeBorder(Theme.hairline) }
        }
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
        .padding(isMine ? .leading : .trailing, 60)
    }
}

extension PhoneNotification.Message: Hashable {
    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(text)
        hasher.combine(time)
    }
}

/// The edges of the cards behind the first one, which open the stack.
private struct StackEdge: View {
    let count: Int
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("\(count) more")
                .contentTransition(.numericText(value: Double(count)))
                .animation(.smooth(duration: 0.3), value: count)
                .font(Theme.caption)
                .foregroundStyle(hovering ? Theme.ink : Theme.secondaryInk)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .padding(.top, 14)
                .background {
                    ZStack(alignment: .top) {
                        if count > 1 { edge.padding(.horizontal, 14).offset(y: 7) }
                        edge
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.bottom, count > 1 ? 7 : 0)
        .offset(y: hovering ? 2 : 0)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityHidden(true) // The card has the same action.
    }

    private var edge: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Theme.surface)
            .strokeBorder(Theme.hairline)
    }
}

/// Looks at the clock by itself, so that the card isn't drawn again for it.
private struct AgeText: View {
    let time: Int64

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            Text(NotificationText.age(of: time, now: timeline.date))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
    }
}

private struct CardButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { CardButtonLabel(symbol: symbol) }
            .buttonStyle(.plain)
            .help(label)
            .accessibilityLabel(label)
    }
}

private struct CardButtonLabel: View {
    let symbol: String
    @State private var hovering = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(hovering ? Theme.ink : Theme.secondaryInk)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Theme.primary.opacity(hovering ? 0.12 : 0)))
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

private struct SnoozeMenu: View {
    let onSnooze: (_ minutes: Int) -> Void

    var body: some View {
        Menu {
            Section("Bring it back in") {
                ForEach(NotificationText.snoozeTimes, id: \.minutes) { time in Button(time.title) { onSnooze(time.minutes) } }
            }
        } label: {
            CardButtonLabel(symbol: "clock")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Snooze")
        .accessibilityLabel("Snooze")
    }
}

/// Says no.
private struct Shake: GeometryEffect {
    var shakes: Double

    var animatableData: Double {
        get { shakes }
        set { shakes = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 5 * sin(shakes * 3 * 2 * .pi), y: 0))
    }
}
