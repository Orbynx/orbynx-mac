import OrbynxProtocol
import SwiftUI

/// The microphones and speakers that the phone can use for its call, next to
/// each other. One click switches to another.
///
/// Without the right to do that, it shows the usual ones, and a click explains
/// how to get it.
struct AudioSourcePicker: View {
    let line: PhoneLine
    /// In the narrow panel, the names are below the symbols.
    var isNarrow = false
    @State private var showsHelp = false
    /// The phone allows it, but says nothing about this call.
    @State private var isMissing = false

    /// So many fit next to each other.
    private static let columns = 4

    var body: some View {
        content
            .task(id: line.allowsAudio && line.audio == nil) {
                isMissing = false
                guard line.allowsAudio, line.audio == nil else { return }
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { isMissing = true }
            }
            .animation(.smooth(duration: 0.25), value: line.audio?.devices)
            .animation(.smooth(duration: 0.25), value: line.audio?.device)
    }

    @ViewBuilder private var content: some View {
        if let audio = line.audio, !audio.devices.isEmpty {
            grid(count: audio.devices.count) {
                ForEach(audio.devices) { device in
                    AudioSourceTile(
                        symbol: device.symbol, name: device.name, isNarrow: isNarrow, isSelected: audio.hasDevice && audio.device == device.id,
                        isWaiting: line.switchingTo == device.id, isEnabled: line.switchingTo == nil
                    ) { line.use(device.id) }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Microphone and speaker of the call")
        } else if !line.allowsAudio {
            VStack(spacing: 8) {
                grid(count: CallText.usualSources.count) {
                    ForEach(CallText.usualSources, id: \.name) { source in
                        AudioSourceTile(symbol: source.symbol, name: source.name, isNarrow: isNarrow) { showsHelp = true }
                    }
                }
                .opacity(0.55)
                Button { showsHelp = true } label: {
                    Text("Needs one setup step. Show how")
                        .font(Theme.caption)
                        .foregroundStyle(Theme.primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .popover(isPresented: $showsHelp, arrowEdge: .bottom) { CallAudioHelp() }
        } else if isMissing {
            Text("The phone doesn't say where this call's sound goes. Switch it there.")
                .font(Theme.caption)
                .foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func grid(count: Int, @ViewBuilder _ tiles: () -> some View) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: max(1, min(count, Self.columns))), spacing: 8, content: tiles)
    }
}

private struct AudioSourceTile: View {
    let symbol: String
    /// From the phone.
    let name: String
    let isNarrow: Bool
    var isSelected = false
    var isWaiting = false
    var isEnabled = true
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            let layout = isNarrow ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ZStack {
                    Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).opacity(isWaiting ? 0 : 1)
                    if isWaiting { ProgressView().controlSize(.small) }
                }
                .frame(width: 22, height: 18)
                Text(verbatim: name).font(.system(size: isNarrow ? 11 : 12.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(isSelected ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .frame(height: isNarrow ? 54 : 38)
            .background {
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                if isSelected { shape.fill(Theme.accent) } else { shape.fill(Theme.primary.opacity(hovering && isEnabled ? 0.16 : 0.07)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(UndimmedButtonStyle())
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
