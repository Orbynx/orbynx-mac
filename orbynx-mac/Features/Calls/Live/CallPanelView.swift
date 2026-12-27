import OrbynxProtocol
import SwiftUI

/// The content of `CallPanel`.
struct CallPanelView: View {
    let panel: CallPanel
    let device: (_ id: String) -> LinkedDevice?
    let line: (_ id: String) -> PhoneLine
    let canText: (_ id: String) -> Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear
            if let id = panel.deviceId, let device = device(id) {
                CallPanelCard(
                    deviceName: device.name, line: line(id), canText: canText(id), onOpen: panel.open, onHide: panel.hide
                )
                .id(id)
                .frame(width: CallPanel.width)
                .padding(16)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 40)))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.82), value: panel.deviceId)
        .environment(\.colorScheme, Theme.isDark ? .dark : .light)
    }
}

/// The calls of one phone: large while it rings, small after that.
struct CallPanelCard: View {
    let deviceName: String
    let line: PhoneLine
    let canText: Bool
    let onOpen: () -> Void
    let onHide: () -> Void
    @State private var showsReplies = false
    /// The last call, while the card fades out.
    @State private var last: PhoneLine.Call?

    private var main: PhoneLine.Call? { line.main ?? (line.notice == nil ? last : nil) }

    var body: some View {
        VStack(spacing: 14) {
            top
            if let main {
                if main.isRinging { ringing(main) } else { ongoing(main) }
                ForEach(line.calls.filter { $0.id != main.id }) { OtherCallRow(line: line, call: $0) }
            }
            if let notice = line.notice {
                CallNotice(notice: notice) { line.hideNotice() }
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.primary.opacity(0.07)))
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Theme.raised)
                // Small: clicks on a shadow would not reach the app behind it.
                .shadow(color: .black.opacity(Theme.isDark ? 0.5 : 0.22), radius: 12, y: 5)
        )
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.edge))
        .animation(.smooth(duration: 0.28), value: line.calls)
        .animation(.smooth(duration: 0.28), value: line.notice)
        .animation(.smooth(duration: 0.28), value: showsReplies)
        .onChange(of: line.main, initial: true) { _, new in
            if new?.id != last?.id { showsReplies = false }
            if let new { last = new }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Call on \(deviceName)")
    }

    private var top: some View {
        HStack(spacing: 7) {
            Button(action: onOpen) {
                HStack(spacing: 7) {
                    OrbitMark(size: 18, animated: false)
                    Text(verbatim: deviceName).lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold))
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.secondaryInk)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Calls in Orbynx")
            Spacer(minLength: 0)
            Button(action: onHide) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Theme.secondaryInk)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Theme.primary.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Hide. The call goes on.")
            .accessibilityLabel("Hide")
        }
    }

    private func ringing(_ call: PhoneLine.Call) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 11) {
                CallAvatar(call: call, size: 76).padding(.vertical, 12)
                VStack(spacing: 4) {
                    Text(verbatim: call.title)
                        .font(Theme.display(20))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if call.name != nil, let number = call.number {
                        Text(verbatim: number).font(.system(size: 12.5)).foregroundStyle(Theme.secondaryInk).lineLimit(1)
                    }
                    CallStatus(call: call)
                }
            }
            HStack(alignment: .top) {
                if call.actions.contains(.decline) {
                    CallButton(symbol: "phone.down.fill", title: "Decline", style: .end, isWaiting: line.pending[call.id] == .decline) {
                        line.perform(.decline, on: call.id)
                    }
                    .frame(maxWidth: .infinity)
                    if call.textNumber != nil {
                        CallButton(symbol: "message.fill", title: "Reply", style: showsReplies ? .on : .plain) { showsReplies.toggle() }
                            .frame(maxWidth: .infinity)
                    }
                }
                if call.actions.contains(.answer) {
                    CallButton(symbol: "phone.fill", title: "Answer", style: .answer, isWaiting: line.pending[call.id] == .answer) {
                        line.perform(.answer, on: call.id)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if showsReplies {
                CallReplies(canText: canText) { text in
                    showsReplies = false
                    line.decline(call.id, saying: text)
                }
                .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
    }

    private func ongoing(_ call: PhoneLine.Call) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                CallAvatar(call: call, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: call.title).font(Theme.title).foregroundStyle(Theme.ink).lineLimit(1)
                    CallStatus(call: call)
                }
                Spacer(minLength: 0)
            }
            CallControls(line: line, call: call, size: 44)
            AudioSourcePicker(line: line, isNarrow: true)
        }
    }
}
