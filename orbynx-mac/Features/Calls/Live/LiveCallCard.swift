import OrbynxProtocol
import SwiftUI

/// The calls that go on now, at the top of the Calls page.
struct LiveCallCard: View {
    let line: PhoneLine
    let main: PhoneLine.Call
    let canText: Bool
    @State private var showsReplies = false

    private var others: [PhoneLine.Call] { line.calls.filter { $0.id != main.id } }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 18) {
                CallAvatar(call: main, size: 58)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: main.title)
                        .font(Theme.display(20))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    HStack(spacing: 8) {
                        CallStatus(call: main).fixedSize()
                        if main.name != nil, let number = main.number {
                            Text(verbatim: number).font(.system(size: 12.5)).foregroundStyle(Theme.tertiaryInk).lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 0)
                if main.isRinging { ringing } else { CallControls(line: line, call: main) }
            }
            if !main.isRinging { AudioSourcePicker(line: line) }
            ForEach(others) { OtherCallRow(line: line, call: $0) }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .cardStyle(cornerRadius: 24, elevated: true)
        .onChange(of: main.id) { showsReplies = false }
        .animation(.smooth(duration: 0.3), value: line.calls)
    }

    private var ringing: some View {
        HStack(alignment: .top, spacing: 18) {
            if main.actions.contains(.decline), main.textNumber != nil {
                CallButton(symbol: "message.fill", title: "Reply", size: 46) { showsReplies = true }
                    .popover(isPresented: $showsReplies, arrowEdge: .bottom) {
                        CallReplies(canText: canText) { text in
                            showsReplies = false
                            line.decline(main.id, saying: text)
                        }
                        .padding(14)
                        .frame(width: 310, height: canText ? 222 : 84)
                        .background(Theme.surface)
                    }
            }
            if main.actions.contains(.decline) {
                CallButton(symbol: "phone.down.fill", title: "Decline", style: .end, size: 46, isWaiting: line.pending[main.id] == .decline) {
                    line.perform(.decline, on: main.id)
                }
            }
            if main.actions.contains(.answer) {
                CallButton(symbol: "phone.fill", title: "Answer", style: .answer, size: 46, isWaiting: line.pending[main.id] == .answer) {
                    line.perform(.answer, on: main.id)
                }
            }
        }
    }
}
