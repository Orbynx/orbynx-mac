import OrbynxProtocol
import SwiftUI

/// The picture of who is calling. Rings spread from it until someone answers.
struct CallAvatar: View {
    let call: PhoneLine.Call
    var size: CGFloat = 64
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isWaiting: Bool { call.state == .ringing || call.state == .dialing }

    var body: some View {
        ContactAvatar(name: call.title == call.number ? nil : call.name, size: size)
            .background {
                if isWaiting && !reduceMotion {
                    ForEach(0..<2) { index in
                        Ring(color: call.isRinging ? Theme.success : Theme.primary, delay: Double(index) * 0.9)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.3), value: isWaiting)
    }

    private struct Ring: View {
        let color: Color
        let delay: Double
        @State private var isWide = false

        var body: some View {
            Circle()
                .stroke(color.opacity(isWide ? 0 : 0.5), lineWidth: 2)
                .scaleEffect(isWide ? 1.5 : 1)
                .onAppear {
                    withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(delay)) { isWide = true }
                }
        }
    }
}

/// What a call is doing, or for how long it has been going on.
struct CallStatus: View {
    let call: PhoneLine.Call

    var body: some View {
        HStack(spacing: 6) {
            if call.state == .active {
                StatusDot(status: .connected)
                if let since = call.since {
                    Text(since, style: .timer).monospacedDigit()
                } else {
                    Text(call.stateTitle)
                }
            } else {
                Text(call.stateTitle)
            }
        }
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(call.isRinging ? Theme.success : Theme.secondaryInk)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// A second call: what it is, and the one thing to do with it.
struct OtherCallRow: View {
    let line: PhoneLine
    let call: PhoneLine.Call

    var body: some View {
        HStack(spacing: 10) {
            ContactAvatar(name: call.name, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: call.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(call.stateTitle).font(.system(size: 11)).foregroundStyle(Theme.secondaryInk)
            }
            Spacer(minLength: 0)
            if call.actions.contains(.answer) {
                button("Answer", .answer)
            } else if call.actions.contains(.resume) {
                button("Resume", .resume)
            }
            if call.actions.contains(.decline) {
                button("Decline", .decline)
            } else if call.actions.contains(.end) {
                button("End", .end)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 8)
        .frame(height: 44)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.primary.opacity(0.07)))
    }

    private func button(_ title: String, _ action: CallAction) -> some View {
        Button(title) { line.perform(action, on: call.id) }
            .buttonStyle(SecondaryButtonStyle(height: 26, isDestructive: action == .decline || action == .end))
            .disabled(line.pending[call.id] != nil)
    }
}

/// Something that didn't work, or a text that was sent.
struct CallNotice: View {
    let notice: PhoneLine.Notice
    var onClose: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Image(systemName: notice.isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(notice.isProblem ? Theme.warning : Theme.success)
            Text(verbatim: notice.text)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.secondaryInk).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .font(.system(size: 12.5, weight: .medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}
