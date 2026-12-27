import OrbynxProtocol
import SwiftUI

/// The left half of the Calls page: the calls that are over, by day.
struct CallHistoryPane: View {
    @Bindable var browser: CallBrowser
    let actions: CallActions
    @FocusState private var isSearching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var list: SearchableList<CallRecord> { browser.history }

    var body: some View {
        CallPane(title: "Recent") {
            KindPicker(onlyMissed: list.isNarrowed) { list.narrow($0) }
        } search: {
            SearchField(text: Binding { list.query } set: { list.search($0) }, prompt: "Search calls")
                .focused($isSearching)
                .onKeyPress(.escape) {
                    list.search("")
                    isSearching = false
                    return .handled
                }
                .background { Button("Search calls") { isSearching = true }.keyboardShortcut("f", modifiers: .command).hidden() }
                .help("Search calls (⌘F)")
        } content: {
            ZStack {
                if list.shown.items.isEmpty { empty.transition(.opacity) } else { rows.id(ObjectIdentifier(list.shown)).transition(.opacity) }
            }
            .animation(.easeOut(duration: 0.18), value: ObjectIdentifier(list.shown))
        }
    }

    private var rows: some View {
        let rows = CallRow.rows(list.shown.items)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(rows) { row in
                    switch row {
                    case .day(let date):
                        Text(MessageText.day(date))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Theme.secondaryInk)
                            .padding(.leading, 12)
                            .padding(.top, 14)
                            .padding(.bottom, 5)
                            .accessibilityAddTraits(.isHeader)
                    case .group(let group):
                        CallGroupRow(group: group, query: list.query, isOpen: browser.openGroup == group.id, actions: actions) {
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) {
                                browser.openGroup = browser.openGroup == group.id ? nil : group.id
                            }
                        }
                    }
                }
                if list.shown.hasMore { more }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 18)
        }
    }

    private var more: some View {
        LoadMoreRow(isLoading: list.shown.isLoadingMore, title: "Show More", action: list.shown.loadMore)
            .onAppear { if !list.shown.couldNotLoadMore { list.shown.loadMore() } }
            // One row for each page, or it appears only once.
            .id(list.shown.next)
    }

    @ViewBuilder private var empty: some View {
        if list.shown.status == .loaded {
            if !list.query.isEmpty {
                PaneHint(symbol: "magnifyingglass", title: "Nothing found")
            } else if list.isNarrowed {
                PaneHint(symbol: "checkmark.circle", title: "No missed calls")
            } else {
                PaneHint(symbol: "phone", title: "No calls yet")
            }
        } else if case .failed = list.shown.status {
            PaneHint(symbol: "exclamationmark.triangle", title: "The calls could not be loaded", onTryAgain: list.shown.reload)
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

/// What the rows of both halves can do. `nil` while the phone can't.
struct CallActions {
    var onCall: ((_ number: String, _ name: String?) -> Void)?
    var onText: ((_ number: String, _ name: String?) -> Void)?
}

/// All calls, or only the missed ones.
private struct KindPicker: View {
    let onlyMissed: Bool
    let onPick: (Bool) -> Void
    @Namespace private var shape

    var body: some View {
        HStack(spacing: 2) {
            option("All", isMissed: false)
            option("Missed", isMissed: true)
        }
        .padding(3)
        .background(Capsule().fill(Theme.primary.opacity(0.08)))
        .animation(.spring(response: 0.3, dampingFraction: 0.82), value: onlyMissed)
    }

    private func option(_ title: String, isMissed: Bool) -> some View {
        let isSelected = onlyMissed == isMissed
        return Button { onPick(isMissed) } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isSelected ? Theme.onAccent : Theme.secondaryInk)
                .padding(.horizontal, 11)
                .frame(height: 24)
                .background { if isSelected { Capsule().fill(Theme.accent).matchedGeometryEffect(id: "selected", in: shape) } }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One or more calls with the same person. A click shows each of them.
private struct CallGroupRow: View {
    let group: CallGroup
    let query: String
    let isOpen: Bool
    let actions: CallActions
    let onToggle: () -> Void
    @State private var hovering = false

    private var call: CallRecord { group.newest }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Button(action: onToggle) { summary.contentShape(Rectangle()) }.buttonStyle(.plain)
                CallRowButtons(number: call.numberOrNil, name: call.nameOrNil, isProminent: hovering || isOpen, actions: actions)
            }
            .frame(height: 58)
            if isOpen { details.transition(.opacity.combined(with: .offset(y: -6))) }
        }
        .padding(.horizontal, 10)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Theme.primary.opacity(isOpen ? (Theme.isDark ? 0.13 : 0.07) : hovering ? (Theme.isDark ? 0.09 : 0.05) : 0))
        }
        .clipped()
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .modifier(CallRowMenu(number: call.numberOrNil, name: call.nameOrNil, actions: actions))
    }

    private var summary: some View {
        HStack(spacing: 11) {
            ContactAvatar(name: call.nameOrNil, size: 38)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(MessageText.highlighted(call.title, query)).lineLimit(1)
                    if group.calls.count > 1 { Text(verbatim: "(\(group.calls.count))").fixedSize() }
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(call.isMissed ? Theme.danger : Theme.ink)
                HStack(spacing: 5) {
                    Image(systemName: call.kind.symbol).font(.system(size: 9.5, weight: .bold)).foregroundStyle(call.kind.color)
                    Text(verbatim: group.calls.count > 1 ? call.kind.title : CallText.detail(of: call)).lineLimit(1)
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryInk)
            }
            Spacer(minLength: 0)
            Text(verbatim: CallText.time(call.time))
                .font(.system(size: 11.5))
                .monospacedDigit()
                .foregroundStyle(Theme.tertiaryInk)
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(isOpen ? "Hides the details" : "Shows the details")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 7) {
            if call.nameOrNil != nil, let number = call.numberOrNil {
                Text(verbatim: number).foregroundStyle(Theme.ink).textSelection(.enabled)
            }
            // A long list in a row would be slow. The rest is only a number.
            ForEach(group.calls.prefix(12)) { one in
                HStack(spacing: 7) {
                    Image(systemName: one.kind.symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(one.kind.color).frame(width: 14)
                    Text(verbatim: CallText.detail(of: one))
                    Spacer(minLength: 0)
                    Text(verbatim: CallText.time(one.time)).monospacedDigit()
                }
            }
            if group.calls.count > 12 { Text(verbatim: "and \(group.calls.count - 12) more") }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.secondaryInk)
        .padding(.leading, 49)
        .padding(.trailing, 6)
        .padding(.bottom, 12)
    }
}
