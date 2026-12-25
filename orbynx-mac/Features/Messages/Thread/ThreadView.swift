import OrbynxProtocol
import SwiftUI

/// The right side of the Messages page: who it is with, the texts, and the
/// field to answer. The texts scroll under both bars.
struct ThreadView: View {
    let thread: ConversationThread
    /// Whether the phone can be asked.
    let isReady: Bool

    @State private var isAtBottom = true
    @State private var isNearTop = false
    /// The row that glows, because the user searched for it.
    @State private var pointedOut: ThreadRow.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var texts: PagedList<TextMessage> { thread.texts }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                ThreadHeader(conversation: thread.conversation, isReady: isReady, onRefresh: texts.reload)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                MessageInput(thread: thread, isReady: isReady)
            }
            // Outside, so that no text shows above or below the bars.
            .padding(.leading, 16)
            .padding([.top, .trailing, .bottom], 24)
    }

    @ViewBuilder private var content: some View {
        if !thread.rows.isEmpty {
            bubbles
        } else {
            switch texts.status {
            case .waiting where !isReady, .failed(.offline):
                PageMessage(symbol: "wifi.slash", title: "Not connected", detail: "The texts appear once the phone connects.")
            case .waiting, .loading:
                ProgressView()
            case .loaded:
                PageMessage(symbol: "message", title: "No texts", detail: "They may have been deleted on the phone.")
            case .failed:
                PageMessage(symbol: "exclamationmark.triangle", title: "The texts could not be loaded", detail: "Try again in a moment.", onTryAgain: texts.reload)
            }
        }
    }

    private var bubbles: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if texts.hasMore {
                        LoadMoreRow(isLoading: texts.isLoadingMore, title: "Show Earlier Texts", action: texts.loadMore)
                    }
                    ForEach(thread.rows) { row in
                        ThreadRowView(
                            row: row, isPointedOut: pointedOut == row.id, canSendAgain: isReady && thread.number != nil,
                            onSendAgain: { thread.sendAgain(row.id) }, onDiscard: { thread.discard(row.id) }
                        )
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14)))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(.bottom)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.visibleRect.maxY >= geometry.contentSize.height - 60
            } action: { _, isAtBottom in self.isAtBottom = isAtBottom }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.visibleRect.minY < 240
            } action: { _, isNearTop in
                self.isNearTop = isNearTop
                if isNearTop, !texts.couldNotLoadMore { texts.loadMore() }
            }
            .onChange(of: thread.rows.last?.id) {
                // Someone who reads old texts stays there, unless they wrote one just now.
                guard let last = thread.rows.last, case .bubble(let bubble) = last.content, isAtBottom || bubble.state == .sending else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { scroll.scrollTo(last.id, anchor: .bottom) }
            }
            .onChange(of: texts.items.last?.id) { old, _ in
                // Older ones came before it. The user stays where they are.
                guard isNearTop, let old, let row = thread.rows.first(where: { $0.id == old }) else { return }
                scroll.scrollTo(row.id, anchor: .top)
            }
            .onChange(of: thread.revealed, initial: true) { _, revealed in
                guard let revealed else { return }
                Task {
                    // Opened just now, it scrolls to the end first.
                    try? await Task.sleep(for: .milliseconds(120))
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { scroll.scrollTo(revealed.row, anchor: .center) }
                    withAnimation(.easeOut(duration: 0.25)) { pointedOut = revealed.row }
                    try? await Task.sleep(for: .seconds(1.8))
                    withAnimation(.easeOut(duration: 0.6)) { pointedOut = nil }
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.86), value: thread.rows.last?.id)
        }
    }
}

/// The bar at the top: who the conversation is with.
private struct ThreadHeader: View {
    let conversation: Conversation
    let isReady: Bool
    var onRefresh: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ContactAvatar(conversation, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: conversation.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                if let subtitle = conversation.subtitle {
                    Text(verbatim: subtitle)
                        .font(Theme.caption)
                        .foregroundStyle(Theme.secondaryInk)
                        .textSelection(.enabled)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            RoundButton(symbol: "arrow.clockwise", label: "Refresh", isEnabled: isReady, action: onRefresh)
                .keyboardShortcut("r", modifiers: .command)
        }
        .padding(.horizontal, 14)
        .frame(height: 60)
        .modifier(FloatingBar())
    }
}

/// A bar that the texts scroll under.
struct FloatingBar: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content
            .background(shape.fill(Theme.surface.opacity(Theme.isDark ? 0.78 : 0.86)))
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(Theme.edge))
            .shadow(color: Theme.shadow(0.06), radius: 12, y: 4)
    }
}
