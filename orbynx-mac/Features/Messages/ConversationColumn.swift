import OrbynxProtocol
import SwiftUI

/// The left side of the Messages page: the search, the button for a new
/// message, and the conversations.
struct ConversationColumn: View {
    let browser: MessageBrowser
    let deviceName: String
    var onCompose: () -> Void

    @FocusState private var isSearching: Bool

    /// What was found, or else everything.
    private var shown: PagedList<Conversation> { browser.results ?? browser.conversations }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                // Like on the other pages.
                VStack(alignment: .leading, spacing: 4) {
                    Text("Messages")
                        .font(Theme.display(26))
                        .foregroundStyle(Theme.ink)
                    Text(verbatim: "SMS on \(deviceName)" + (browser.isReady ? "" : ", last known"))
                        .font(Theme.body)
                        .foregroundStyle(Theme.secondaryInk)
                        .lineLimit(1)
                }
                HStack(spacing: 9) {
                    SearchField(text: Binding { browser.query } set: { browser.search($0) }, prompt: "Search messages")
                        .focused($isSearching)
                        .onKeyPress(.escape) {
                            browser.endSearch()
                            isSearching = false
                            return .handled
                        }
                        .background { Button("Search") { isSearching = true }.keyboardShortcut("f", modifiers: .command).hidden() }
                    ComposeButton(isEnabled: browser.isReady, action: onCompose)
                }
            }
            .padding(.leading, 24)
            .padding(.trailing, 16)
            .padding(.top, 24)
            .padding(.bottom, 12)

            ZStack {
                if shown.items.isEmpty {
                    emptyList.transition(.opacity)
                } else {
                    list.id(ObjectIdentifier(shown)).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.18), value: ObjectIdentifier(shown))
            .animation(.easeOut(duration: 0.18), value: shown.items.isEmpty)
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                ForEach(shown.items) { conversation in
                    ConversationRow(
                        conversation: conversation, query: browser.results == nil ? "" : browser.query,
                        unread: browser.unread(in: conversation), isSelected: browser.thread?.conversation.id == conversation.id
                    ) { browser.open(conversation) }
                }
                if shown.hasMore {
                    LoadMoreRow(isLoading: shown.isLoadingMore, title: "Show More", action: shown.loadMore)
                        .onAppear { if !shown.couldNotLoadMore { shown.loadMore() } }
                        // One row for each page, or it appears only once.
                        .id(shown.next)
                }
            }
            // The pictures line up with the title.
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.bottom, 24)
            .animation(.smooth(duration: 0.3), value: shown.items.map(\.id))
        }
        .scrollIndicators(.automatic)
    }

    @ViewBuilder private var emptyList: some View {
        if browser.results != nil {
            hint("magnifyingglass", "Nothing found")
        } else if shown.status == .loaded {
            hint("message", "No messages yet")
        } else {
            Color.clear // The page says why.
        }
    }

    private func hint(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.accent)
            Text(title).font(Theme.body).foregroundStyle(Theme.secondaryInk)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The round button with the plus.
private struct ComposeButton: View {
    let isEnabled: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 34, height: 34)
                .background(
                    Circle().fill(Theme.accent)
                        .shadow(color: Theme.primary.opacity(hovering ? 0.42 : 0.24), radius: hovering ? 10 : 6, y: Theme.isDark ? 1 : 3)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("n", modifiers: .command)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
        .scaleEffect(hovering && isEnabled ? 1.05 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: hovering)
        .onHover { hovering = $0 }
        .help("New message (⌘N)")
        .accessibilityLabel("New message")
    }
}

/// The end of what is loaded.
struct LoadMoreRow: View {
    let isLoading: Bool
    let title: String
    let action: () -> Void

    var body: some View {
        ZStack {
            if isLoading {
                ProgressView().controlSize(.small)
            } else {
                Button(title, action: action).buttonStyle(SecondaryButtonStyle(height: 26))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
    }
}

private struct ConversationRow: View {
    let conversation: Conversation
    /// What to point out in the text.
    let query: String
    let unread: Int
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                ContactAvatar(conversation)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(MessageText.highlighted(conversation.title, query))
                            .font(.system(size: 13.5, weight: unread > 0 ? .bold : .semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(verbatim: MessageText.age(of: conversation.text.time))
                            .font(.system(size: 11, weight: unread > 0 ? .semibold : .regular))
                            .foregroundStyle(unread > 0 ? Theme.primary : Theme.tertiaryInk)
                            .fixedSize()
                    }
                    HStack(spacing: 6) {
                        if conversation.text.state == .failed {
                            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.danger)
                        }
                        snippet
                            .font(.system(size: 12, weight: unread > 0 ? .medium : .regular))
                            .foregroundStyle(unread > 0 ? Theme.ink : Theme.secondaryInk)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if unread > 0 {
                            Text(verbatim: unread > 99 ? "99+" : "\(unread)")
                                .font(.system(size: 10.5, weight: .bold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.onAccent)
                                .padding(.horizontal, 6)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Capsule().fill(Theme.accent))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 62)
            .background {
                let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
                shape.fill(Theme.primary.opacity(isSelected ? (Theme.isDark ? 0.2 : 0.11) : hovering ? (Theme.isDark ? 0.09 : 0.05) : 0))
                if isSelected { shape.strokeBorder(Theme.primary.opacity(0.28)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .animation(.easeOut(duration: 0.18), value: isSelected)
        .animation(.spring(response: 0.32, dampingFraction: 0.75), value: unread)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(conversation.title), \(conversation.text.text), \(MessageText.age(of: conversation.text.time))")
        .accessibilityValue(unread == 0 ? "" : unread == 1 ? "1 unread" : "\(unread) unread")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var snippet: Text {
        let text = Text(MessageText.highlighted(MessageText.excerpt(conversation.text.text, around: query), query))
        return conversation.text.mine ? Text("You: \(text)") : text
    }
}
