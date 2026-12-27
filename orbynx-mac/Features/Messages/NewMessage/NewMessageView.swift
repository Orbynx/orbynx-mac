import OrbynxProtocol
import SwiftUI

/// The dialog for a new message: who gets it, from the phone's contacts or as
/// a number, and the text.
struct NewMessageView: View {
    @Bindable var message: NewMessage
    let deviceName: String
    let isReady: Bool
    /// Closes the dialog. With who got the text, if it was sent.
    var onClose: (_ sent: [(number: String, conversation: Conversation.ID?)]) -> Void

    private enum Field { case recipients, text }
    @FocusState private var focus: Field?

    private var canSend: Bool { isReady && message.canSend }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("New Message")
                    .font(Theme.display(22))
                    .foregroundStyle(Theme.ink)
                Text(verbatim: "Sent as SMS from \(deviceName), with its mobile plan.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineLimit(1)
            }
            recipients
            suggestions
            textField
            footer
        }
        .padding(26)
        // Fixed: views with wrapping text can make a window try sizes forever.
        .frame(width: 540, height: 620)
        .background(Backdrop())
        .preferredColorScheme(Theme.isDark ? .dark : .light)
        .interactiveDismissDisabled(message.isSending)
        .onAppear { focus = message.recipients.isEmpty ? .recipients : .text }
    }

    // MARK: - Recipients

    private var recipients: some View {
        ScrollView {
            FlowLayout {
                ForEach(message.recipients) { recipient in
                    RecipientChip(recipient: recipient, failure: message.failures[recipient.id]) { message.remove(recipient.id) }
                }
                TextField(
                    message.recipients.isEmpty ? "Name or phone number" : "Add another",
                    text: Binding { message.query } set: { message.search($0) }
                )
                .textFieldStyle(.plain)
                .font(Theme.body)
                .foregroundStyle(Theme.ink)
                .frame(height: 28)
                .focused($focus, equals: .recipients)
                .onSubmit {
                    if message.query.isEmpty { focus = .text } else { message.addTyped() }
                }
                .onKeyPress(KeyEquivalent("\u{7F}")) {
                    guard message.query.isEmpty, !message.recipients.isEmpty else { return .ignored }
                    message.removeLast()
                    return .handled
                }
                .accessibilityLabel("To")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.bottom)
        .frame(height: message.recipients.count > 2 ? 78 : 44)
        .modifier(FieldFrame(isFocused: focus == .recipients))
        .disabled(message.isSending)
        .animation(.smooth(duration: 0.2), value: message.recipients)
    }

    private var suggestions: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                if let number = message.typedNumber {
                    SuggestionRow(name: nil, title: "Send to \(number)", detail: "Press Return to add it", isAdded: false, action: message.addTyped)
                }
                ForEach(message.contacts.items) { contact in
                    SuggestionRow(
                        name: contact.name, title: contact.name, detail: [contact.number, contact.typeOrNil].compactMap(\.self).joined(separator: " · "),
                        isAdded: message.isAdded(contact.number)
                    ) {
                        message.toggle(contact)
                        focus = .recipients
                    }
                }
                if message.contacts.hasMore {
                    LoadMoreRow(isLoading: message.contacts.isLoadingMore, title: "Show More", action: message.contacts.loadMore)
                        .onAppear { if !message.contacts.couldNotLoadMore { message.contacts.loadMore() } }
                        .id(message.contacts.next)
                }
            }
            .padding(6)
        }
        .overlay { hint }
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface.opacity(Theme.isDark ? 0.5 : 0.7)).strokeBorder(Theme.hairline))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .disabled(message.isSending)
    }

    @ViewBuilder private var hint: some View {
        if message.contacts.items.isEmpty, message.typedNumber == nil {
            switch message.contacts.status {
            case .waiting, .loading:
                ProgressView()
            case .loaded:
                text(message.query.isEmpty ? "No contacts on the phone. Type a number instead." : "Nobody found. Type a whole number to write to it.")
            case .failed(.noAccess):
                text("Type a phone number. To pick a name, open Orbynx on the phone, tap this Mac and choose Allow Contacts.")
            case .failed:
                text("The contacts could not be loaded. You can type a phone number.")
            }
        }
    }

    private func text(_ text: String) -> some View {
        Text(text)
            .font(Theme.body)
            .foregroundStyle(Theme.secondaryInk)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .frame(maxWidth: 320)
            .padding(20)
    }

    // MARK: - Text

    private var textField: some View {
        TextField("Text message", text: $message.text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .foregroundStyle(Theme.ink)
            .lineLimit(4, reservesSpace: true)
            .focused($focus, equals: .text)
            .onSubmit(send)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .modifier(FieldFrame(isFocused: focus == .text))
            .disabled(message.isSending)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(verbatim: notice ?? "")
                .font(Theme.caption)
                .foregroundStyle(Theme.danger)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(notice ?? "")
            Button("Cancel") { onClose([]) }
                .buttonStyle(SecondaryButtonStyle(height: 38))
                .keyboardShortcut(.cancelAction)
                .disabled(message.isSending)
            Button(action: send) {
                HStack(spacing: 8) {
                    if message.isSending { ProgressView().controlSize(.small).tint(Theme.onAccent) }
                    Text(message.isSending ? "Sending…" : message.recipients.count > 1 ? "Send to \(message.recipients.count)" : "Send")
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!canSend)
        }
        .frame(height: 46)
    }

    /// What went wrong, or what is missing.
    private var notice: String? {
        if !isReady { return "The phone isn't connected." }
        if message.isTooLong { return "The text is longer than \(SendTextRequest.maxLength.formatted()) characters." }
        guard let failed = message.recipients.first(where: { message.failures[$0.id] != nil }), let error = message.failures[failed.id] else { return nil }
        let sent = message.sentCount == 0 ? "" : "Sent to \(MessageText.recipients(message.sentCount)). "
        let others = message.failures.count > 1 ? " and \(MessageText.others(message.failures.count - 1))" : ""
        return "\(sent)\(error.isCertain ? "Not sent" : "Not confirmed") for \(failed.title)\(others). \(error.localizedDescription)"
    }

    private func send() {
        guard canSend else { return }
        Task { if let sent = await message.send() { onClose(sent) } }
    }
}

/// The border of a field, which shows whether it has the focus.
private struct FieldFrame: ViewModifier {
    let isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .background(shape.fill(Theme.surface))
            .clipShape(shape)
            .overlay(shape.strokeBorder(isFocused ? AnyShapeStyle(Theme.primary.opacity(0.6)) : AnyShapeStyle(Theme.hairline), lineWidth: isFocused ? 1.5 : 1))
            .shadow(color: Theme.primary.opacity(isFocused ? 0.12 : 0), radius: 9)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}

private struct RecipientChip: View {
    let recipient: NewMessage.Recipient
    let failure: TextSendError?
    let onRemove: () -> Void

    var body: some View {
        let tint = failure == nil ? Theme.primary : Theme.danger
        HStack(spacing: 6) {
            Text(verbatim: recipient.title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(failure == nil ? Theme.ink : Theme.danger)
                .lineLimit(1)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .heavy))
                    .foregroundStyle(tint)
                    .frame(width: 16, height: 16)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(recipient.title)")
        }
        .padding(.leading, 11)
        .padding(.trailing, 6)
        .frame(height: 28)
        .background(Capsule().fill(tint.opacity(0.13)).strokeBorder(tint.opacity(0.3)))
        .help(recipient.number)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

private struct SuggestionRow: View {
    let name: String?
    let title: String
    let detail: String
    let isAdded: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                ContactAvatar(name: name, size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(verbatim: detail).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Theme.secondaryInk)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: isAdded ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(isAdded ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.tertiaryInk))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 10)
            .frame(height: 50)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.primary.opacity(hovering ? 0.09 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .accessibilityAddTraits(isAdded ? .isSelected : [])
    }
}
