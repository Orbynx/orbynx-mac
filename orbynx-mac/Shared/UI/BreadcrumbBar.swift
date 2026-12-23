import AppKit
import SwiftUI

/// Where the user is, as a row of steps that lead back. Steps in the middle
/// move into a menu when there is no room for them.
struct BreadcrumbBar: View {
    /// From the first step to the current place.
    let steps: [String]
    /// Shown before the first step.
    let rootSymbol: String
    /// Called with the index of a step that is not the last one.
    var onSelect: (Int) -> Void

    static let height: CGFloat = 28

    var body: some View {
        // Its size never depends on the steps, and it measures the names itself.
        // `ViewThatFits` tried every row again in each frame of an animation.
        GeometryReader { place in
            row(hiding: Self.hiddenCount(steps: steps.indices.map(width), available: place.size.width))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: Self.height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Location")
    }

    /// How many steps after the first go into the menu, so that the rest fits.
    /// The first and the last one always stay, and shorten their names if needed.
    static func hiddenCount(steps: [CGFloat], available: CGFloat) -> Int {
        let most = max(0, steps.count - 2)
        return (0..<most).first { count in
            let shown = steps.first! + steps.dropFirst(1 + count).reduce(0, +)
            let joints = CGFloat(steps.count - 1 - count) * jointWidth
            return shown + joints + (count > 0 ? menuWidth + jointWidth : 0) <= available
        } ?? most
    }

    /// A separator with the space around it.
    static let jointWidth: CGFloat = 11
    static let menuWidth: CGFloat = 34

    /// As if it were the current step, whose name is a little wider.
    private func width(of index: Int) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let name = ceil((steps[index] as NSString).size(withAttributes: [.font: font]).width)
        return name + 2 * BreadcrumbStep.padding + (index == 0 ? BreadcrumbStep.symbolWidth : 0)
    }

    private func row(hiding count: Int) -> some View {
        let hidden = steps.indices.dropFirst().prefix(count)
        return HStack(spacing: 2) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, title in
                if index == hidden.first {
                    separator
                    menu(for: Array(hidden))
                }
                if !hidden.contains(index) {
                    if index > 0 { separator }
                    BreadcrumbStep(
                        title: title, symbol: index == 0 ? rootSymbol : nil, isCurrent: index == steps.count - 1
                    ) { onSelect(index) }
                }
            }
        }
    }

    private var separator: some View {
        Image(systemName: "chevron.compact.right")
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.tertiaryInk)
            .accessibilityHidden(true)
    }

    private func menu(for hidden: [Int]) -> some View {
        Menu {
            ForEach(hidden, id: \.self) { index in Button(steps[index]) { onSelect(index) } }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .foregroundStyle(Theme.secondaryInk)
        .padding(.horizontal, 9)
        .frame(height: Self.height)
        .fixedSize()
        .help("Folders in between")
        .accessibilityLabel("Folders in between")
    }
}

private struct BreadcrumbStep: View {
    let title: String
    let symbol: String?
    let isCurrent: Bool
    let action: () -> Void
    @State private var hovering = false

    static let padding: CGFloat = 9
    /// The icon of the first step and the space after it, at most.
    static let symbolWidth: CGFloat = 24

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(.system(size: 11.5, weight: .medium)) }
                Text(title).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: 13, weight: isCurrent ? .semibold : .medium))
            .foregroundStyle(isCurrent || hovering ? Theme.ink : Theme.secondaryInk)
            .padding(.horizontal, Self.padding)
            .frame(height: BreadcrumbBar.height)
            .background(Capsule().fill(hovering && !isCurrent ? AnyShapeStyle(Theme.accentWash) : AnyShapeStyle(.clear)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isCurrent)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

#Preview {
    VStack(alignment: .leading) {
        BreadcrumbBar(steps: ["Internal storage"], rootSymbol: "smartphone") { _ in }
        BreadcrumbBar(steps: ["Internal storage", "DCIM", "Camera"], rootSymbol: "smartphone") { _ in }
        BreadcrumbBar(steps: ["Internal storage", "Documents", "Work", "2026", "December", "Reports"], rootSymbol: "smartphone") { _ in }
            .frame(width: 320)
    }
    .padding(30)
}
