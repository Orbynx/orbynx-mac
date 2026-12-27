import OrbynxProtocol
import SwiftUI

/// The right half of the Calls page: whom to call.
struct CallContactsPane: View {
    let browser: CallBrowser
    let actions: CallActions
    @FocusState private var isSearching: Bool

    private var list: SearchableList<PhoneContact> { browser.contacts }

    var body: some View {
        CallPane(title: "Contacts") {
            EmptyView()
        } search: {
            SearchField(text: Binding { list.query } set: { list.search($0) }, prompt: "Name or phone number")
                .focused($isSearching)
                .onKeyPress(.escape) {
                    list.search("")
                    isSearching = false
                    return .handled
                }
                .background { Button("Search contacts") { isSearching = true }.keyboardShortcut("f", modifiers: [.command, .shift]).hidden() }
                .help("Search contacts, or type a number (⇧⌘F)")
        } content: {
            VStack(spacing: 0) {
                if let number = browser.typedNumber {
                    ContactRow(name: nil, number: number, detail: "Phone number", query: "", actions: actions)
                        .padding(.horizontal, 10)
                        .transition(.opacity)
                }
                ZStack {
                    if list.shown.items.isEmpty { empty.transition(.opacity) } else { rows.id(ObjectIdentifier(list.shown)).transition(.opacity) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.easeOut(duration: 0.18), value: ObjectIdentifier(list.shown))
            .animation(.easeOut(duration: 0.18), value: browser.typedNumber == nil)
        }
    }

    private var rows: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(list.shown.items) { contact in
                    ContactRow(name: contact.name, number: contact.number, detail: detail(of: contact), query: list.query, actions: actions)
                }
                if list.shown.hasMore {
                    LoadMoreRow(isLoading: list.shown.isLoadingMore, title: "Show More", action: list.shown.loadMore)
                        .onAppear { if !list.shown.couldNotLoadMore { list.shown.loadMore() } }
                        .id(list.shown.next)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
    }

    private func detail(of contact: PhoneContact) -> String {
        contact.type.isEmpty ? contact.number : "\(contact.type), \(contact.number)"
    }

    @ViewBuilder private var empty: some View {
        switch list.shown.status {
        case .loaded where list.query.isEmpty: PaneHint(symbol: "person.2", title: "No contacts on the phone")
        case .loaded: if browser.typedNumber == nil { PaneHint(symbol: "magnifyingglass", title: "Nobody found") }
        case .failed(.noAccess): PaneHint(symbol: "lock", title: "The phone doesn't share its contacts")
        case .failed: PaneHint(symbol: "exclamationmark.triangle", title: "The contacts could not be loaded", onTryAgain: list.shown.reload)
        default: ProgressView().controlSize(.small)
        }
    }
}

private struct ContactRow: View {
    let name: String?
    let number: String
    let detail: String
    let query: String
    let actions: CallActions
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 11) {
            ContactAvatar(name: name, size: 38)
            VStack(alignment: .leading, spacing: 4) {
                Text(MessageText.highlighted(name ?? number, query))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(verbatim: detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryInk)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            CallRowButtons(number: number, name: name, isProminent: hovering, actions: actions)
        }
        .padding(.horizontal, 10)
        .frame(height: 58)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Theme.primary.opacity(hovering ? (Theme.isDark ? 0.09 : 0.05) : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .modifier(CallRowMenu(number: number, name: name, actions: actions))
    }
}

// MARK: - Shared by both halves

/// One half of the page: a card with a title, a search and a list.
struct CallPane<Accessory: View, Search: View, Content: View>: View {
    let title: String
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let search: Search
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(title).font(Theme.title).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    accessory
                }
                .frame(height: 30)
                search
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .cardStyle(cornerRadius: 22)
    }
}

struct PaneHint: View {
    let symbol: String
    let title: String
    var onTryAgain: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 22, weight: .medium)).foregroundStyle(Theme.accent)
            Text(title).font(Theme.body).foregroundStyle(Theme.secondaryInk).multilineTextAlignment(.center)
            if let onTryAgain { Button("Try Again", action: onTryAgain).buttonStyle(SecondaryButtonStyle(height: 26)) }
        }
        .padding(20)
        .accessibilityElement(children: .contain)
    }
}

/// Write to or call the person in a row.
struct CallRowButtons: View {
    let number: String?
    let name: String?
    let isProminent: Bool
    let actions: CallActions

    var body: some View {
        // Hidden numbers, and names such as that of a bank, can't be reached.
        HStack(spacing: 6) {
            if let number, SendTextRequest.number(from: number) != nil {
                RowButton(symbol: "message.fill", label: "Message \(name ?? number)", isFilled: false, action: actions.onText.map { act in { act(number, name) } })
                RowButton(symbol: "phone.fill", label: "Call \(name ?? number)", isFilled: isProminent, action: actions.onCall.map { act in { act(number, name) } })
            }
        }
        // The same width in every row, so that the times line up.
        .frame(width: 70, alignment: .trailing)
    }

    private struct RowButton: View {
        let symbol: String
        let label: String
        let isFilled: Bool
        let action: (() -> Void)?
        @State private var hovering = false

        var body: some View {
            Button { action?() } label: {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isFilled ? Theme.onAccent : Theme.primary)
                    .frame(width: 32, height: 32)
                    .background { Circle().fill(isFilled ? Theme.accent : LinearGradient(colors: [Theme.primary.opacity(0.1)], startPoint: .top, endPoint: .bottom)) }
                    .contentShape(Circle())
                    .scaleEffect(hovering ? 1.08 : 1)
            }
            .buttonStyle(UndimmedButtonStyle())
            .disabled(action == nil)
            .opacity(action == nil ? 0.35 : 1)
            .onHover { hovering = $0 }
            .animation(.spring(response: 0.26, dampingFraction: 0.7), value: hovering)
            .help(label)
            .accessibilityLabel(label)
        }
    }
}

struct CallRowMenu: ViewModifier {
    let number: String?
    let name: String?
    let actions: CallActions

    func body(content: Content) -> some View {
        content.contextMenu {
            if let number {
                let canReach = SendTextRequest.number(from: number) != nil
                Button("Call") { actions.onCall?(number, name) }.disabled(!canReach || actions.onCall == nil)
                Button("Send Message") { actions.onText?(number, name) }.disabled(!canReach || actions.onText == nil)
                Divider()
                Button("Copy Number") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(number, forType: .string)
                }
            }
        }
    }
}
