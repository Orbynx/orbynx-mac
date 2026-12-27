import AppKit
import OrbynxProtocol
import SwiftUI

/// A round button for a call, with its name below.
struct CallButton: View {
    enum Style { case answer, end, plain, on }

    let symbol: String
    let title: String
    var style = Style.plain
    var size: CGFloat = 52
    /// It was pressed, and the phone has not done it yet.
    var isWaiting = false
    var isEnabled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                CallButtonFace(symbol: symbol, style: style, size: size, isWaiting: isWaiting, hovering: hovering && isEnabled)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondaryInk)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!isEnabled || isWaiting)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: hovering)
        .accessibilityLabel(title)
        .accessibilityAddTraits(style == .on ? .isSelected : [])
    }
}

/// How a `CallButton` looks.
private struct CallButtonFace: View {
    let symbol: String
    var style = CallButton.Style.plain
    var size: CGFloat = 52
    var isWaiting = false
    var hovering = false

    private var fill: AnyShapeStyle {
        switch style {
        case .answer: AnyShapeStyle(Theme.success)
        case .end: AnyShapeStyle(Theme.danger)
        case .plain: AnyShapeStyle(Theme.primary.opacity(hovering ? 0.18 : 0.09))
        case .on: AnyShapeStyle(Theme.accent)
        }
    }

    private var tint: Color {
        switch style {
        // The status colors are bright in dark palettes.
        case .answer, .end, .on: Theme.onAccent
        case .plain: Theme.ink
        }
    }

    private var glow: Color {
        switch style {
        case .answer: Theme.success
        case .end: Theme.danger
        case .plain: .clear
        case .on: Theme.primary
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(fill)
                .shadow(color: glow.opacity(hovering ? 0.45 : 0.22), radius: hovering ? 10 : 6, y: Theme.isDark ? 0 : 3)
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .opacity(isWaiting ? 0 : 1)
            if isWaiting { ProgressView().controlSize(.small).tint(tint) }
        }
        .foregroundStyle(tint)
        .frame(width: size, height: size)
        .scaleEffect(hovering ? 1.05 : 1)
    }
}

/// What the user can do with a call that isn't ringing: mute, hold, end.
/// Where its sound goes is in `AudioSourcePicker`.
struct CallControls: View {
    let line: PhoneLine
    let call: PhoneLine.Call
    var size: CGFloat = 46

    var body: some View {
        HStack(alignment: .top, spacing: size * 0.38) {
            if let audio = line.audio {
                CallButton(
                    symbol: audio.muted ? "mic.slash.fill" : "mic.fill", title: audio.muted ? "Muted" : "Mute",
                    style: audio.muted ? .on : .plain, size: size
                ) { line.setMuted(!audio.muted) }
            }
            if call.actions.contains(.resume) {
                CallButton(symbol: "play.fill", title: "Resume", style: .on, size: size, isWaiting: line.pending[call.id] == .resume) {
                    line.perform(.resume, on: call.id)
                }
            } else if call.actions.contains(.hold) {
                CallButton(symbol: "pause.fill", title: "Hold", size: size, isWaiting: line.pending[call.id] == .hold) {
                    line.perform(.hold, on: call.id)
                }
            }
            CallButton(
                symbol: "phone.down.fill", title: "End", style: .end, size: size, isWaiting: line.pending[call.id] == .end,
                isEnabled: call.actions.contains(.end)
            ) { line.perform(.end, on: call.id) }
        }
    }
}

/// Why this Mac can't mute a call or choose its microphone yet.
struct CallAudioHelp: View {
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Switch audio from this Mac", systemImage: "headphones")
                .font(Theme.title)
                .foregroundStyle(Theme.ink)
            Text("Android lets Orbynx mute calls and choose their microphone only after a setup step. Connect the phone for debugging, and run this once in the folder of the Mac app:")
                .font(Theme.body)
                .foregroundStyle(Theme.secondaryInk)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(verbatim: CallText.audioCommand)
                    .font(Theme.mono)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                Button(isCopied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(CallText.audioCommand, forType: .string)
                    isCopied = true
                }
                .buttonStyle(SecondaryButtonStyle(height: 26))
            }
            .padding(.leading, 12)
            .padding(.trailing, 7)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.subtleSurface).strokeBorder(Theme.hairline))
            Text("Until then, choose the headset on the phone.")
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryInk)
            Spacer(minLength: 0)
        }
        .padding(18)
        // Fixed: wrapping text can make a popover try sizes forever.
        .frame(width: 370, height: 238)
        .background(Theme.surface)
    }
}

/// Texts to send to the caller instead of answering. One click declines and sends.
struct CallReplies: View {
    /// Whether the phone lets this Mac send texts.
    let canText: Bool
    let onSend: (String) -> Void
    @State private var text = ""

    private var ownText: String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.unicodeScalars.count > SendTextRequest.maxLength ? nil : trimmed
    }

    var body: some View {
        VStack(spacing: 6) {
            if canText {
                ForEach(CallText.replies, id: \.self) { reply in ReplyRow(text: reply) { onSend(reply) } }
                HStack(spacing: 6) {
                    TextField("Your own message", text: $text)
                        .textFieldStyle(.plain)
                        .font(Theme.body)
                        .foregroundStyle(Theme.ink)
                        .onSubmit(sendOwn)
                    Button(action: sendOwn) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Theme.accent))
                    }
                    .buttonStyle(UndimmedButtonStyle())
                    .disabled(ownText == nil)
                    .opacity(ownText == nil ? 0.35 : 1)
                    .accessibilityLabel("Decline and send")
                }
                .padding(.leading, 13)
                .padding(.trailing, 5)
                .frame(height: 34)
                .background(Capsule().fill(Theme.surface).strokeBorder(Theme.hairline))
            } else {
                Text("The phone doesn't let this Mac send texts yet. On the phone, open Orbynx, tap this Mac and choose Allow Messages.")
                    .font(Theme.caption)
                    .foregroundStyle(Theme.secondaryInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sendOwn() { ownText.map(onSend) }
}

private struct ReplyRow: View {
    let text: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 15)).foregroundStyle(Theme.accent).opacity(hovering ? 1 : 0)
            }
            .padding(.leading, 13)
            .padding(.trailing, 9)
            .frame(height: 34)
            .background(Capsule().fill(Theme.primary.opacity(hovering ? 0.15 : 0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(UndimmedButtonStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.14), value: hovering)
        .help("Decline, and send this as SMS")
    }
}
