import OrbynxProtocol
import SwiftUI

/// The picture of a file or folder: a folder in the colors of the theme, or a
/// sheet of paper in the color of the file's type.
struct FileIcon: View {
    let entry: FileEntry
    /// Folders that Android itself makes get a sign. `false` further down.
    var isAtTop = false
    var size: CGFloat = 64

    var body: some View {
        Group {
            if entry.isFolder {
                FolderIcon(symbol: isAtTop ? Self.knownFolders[entry.name.lowercased()] : nil, isEmpty: entry.itemsOrNil == 0, size: size)
            } else {
                SheetIcon(category: FileCategory(name: entry.name, type: entry.typeOrNil), label: label, size: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The extension, if it is short enough to read.
    private var label: String? {
        let text = FileCategory.fileExtension(of: entry.displayName).uppercased()
        return (1...5).contains(text.count) ? text : nil
    }

    private static let knownFolders = [
        "dcim": "camera.fill", "pictures": "photo.fill", "movies": "play.fill", "music": "music.note",
        "download": "arrow.down", "documents": "doc.text.fill", "android": "gearshape.fill", "alarms": "alarm.fill",
        "ringtones": "bell.fill", "notifications": "bell.badge.fill", "podcasts": "mic.fill",
        "audiobooks": "headphones", "recordings": "waveform",
    ]
}

private struct FolderIcon: View {
    let symbol: String?
    let isEmpty: Bool
    let size: CGFloat

    var body: some View {
        let front = RoundedRectangle(cornerRadius: size * 0.12, style: .continuous)
        ZStack(alignment: .bottom) {
            FolderBack()
                .fill(Theme.secondary.mix(with: .black, by: Theme.isDark ? 0.4 : 0.18))
                .frame(height: size * 0.78)
            if !isEmpty {
                // What is inside.
                RoundedRectangle(cornerRadius: size * 0.05, style: .continuous)
                    .fill(LinearGradient(colors: [.white, Color(white: 0.9)], startPoint: .top, endPoint: .bottom))
                    .frame(width: size * 0.8, height: size * 0.5)
                    .offset(y: -size * 0.12)
            }
            front
                .fill(LinearGradient(
                    colors: [Theme.secondary.mix(with: .white, by: 0.14), Theme.primary], startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .overlay(front.fill(RadialGradient(
                    colors: [Theme.highlight.opacity(0.35), .clear], center: .topTrailing, startRadius: 0, endRadius: size * 0.8
                )))
                .overlay(front.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom),
                    lineWidth: max(0.5, size / 80)
                ))
                .overlay {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: size * 0.23, weight: .semibold))
                            .foregroundStyle(Theme.onAccent.opacity(Theme.isDark ? 0.75 : 0.92))
                    }
                }
                .frame(height: size * 0.56)
        }
        .padding(.horizontal, size * 0.02)
        .padding(.bottom, size * 0.08)
        .compositingGroup()
        .shadow(color: Theme.primary.opacity(0.22), radius: size * 0.08, y: size * 0.05)
    }
}

/// The back of a folder, with its tab on the left.
private struct FolderBack: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width * 0.1
        let tab = rect.height * 0.16
        let end = rect.width * 0.42
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY - radius))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
            path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: end - tab * 0.4, y: rect.minY))
            path.addCurve(
                to: CGPoint(x: end + tab, y: rect.minY + tab),
                control1: CGPoint(x: end + tab * 0.4, y: rect.minY), control2: CGPoint(x: end + tab * 0.2, y: rect.minY + tab)
            )
            path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY + tab))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + tab + radius), control: CGPoint(x: rect.maxX, y: rect.minY + tab))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
            path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
            path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
        }
    }
}

private struct SheetIcon: View {
    let category: FileCategory
    let label: String?
    let size: CGFloat

    var body: some View {
        // On dark surfaces, a dark sheet in a brighter color.
        let isDark = Theme.isDark
        let color = isDark ? category.color.mix(with: .white, by: 0.32) : category.color
        let paper: [Color] = isDark
            ? [Theme.surface.mix(with: color, by: 0.3), Theme.surface.mix(with: color, by: 0.14)]
            : [.white, color.mix(with: .white, by: 0.88)]
        let outline = isDark ? Theme.surface.mix(with: color, by: 0.55) : color.mix(with: .white, by: 0.55)
        let foldColors = isDark
            ? [Theme.surface.mix(with: color, by: 0.8), Theme.surface.mix(with: color, by: 0.5)]
            : [color.mix(with: .white, by: 0.35), color.mix(with: .white, by: 0.7)]
        let fold = size * 0.2
        let sheet = SheetShape(fold: fold, radius: size * 0.1)
        sheet
            .fill(LinearGradient(colors: paper, startPoint: .top, endPoint: .bottom))
            .overlay(sheet.stroke(outline, lineWidth: max(0.75, size / 64)))
            .overlay(alignment: .topTrailing) {
                FoldShape(radius: size * 0.05)
                    .fill(LinearGradient(colors: foldColors, startPoint: .bottomLeading, endPoint: .topTrailing))
                    .frame(width: fold, height: fold)
            }
            .overlay {
                Image(systemName: category.symbol)
                    .font(.system(size: size * 0.25, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [color.mix(with: .white, by: 0.15), color], startPoint: .top, endPoint: .bottom))
                    .offset(y: label == nil ? size * 0.05 : -size * 0.06)
            }
            .overlay(alignment: .bottom) {
                if let label {
                    Text(label)
                        .font(.system(size: size * 0.135, weight: .bold, design: .rounded))
                        .foregroundStyle(isDark ? Theme.canvas : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, size * 0.05)
                        .frame(width: size * 0.54, height: size * 0.2)
                        .background(RoundedRectangle(cornerRadius: size * 0.06, style: .continuous).fill(color))
                        .padding(.bottom, size * 0.09)
                }
            }
            .frame(width: size * 0.74, height: size * 0.92)
            .shadow(color: color.opacity(0.2), radius: size * 0.07, y: size * 0.05)
    }
}

/// A sheet without its top right corner.
private struct SheetShape: Shape {
    let fold: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
            path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
            path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY), radius: radius)
            path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
            path.closeSubpath()
        }
    }
}

/// The corner that is folded over.
private struct FoldShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: radius)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

#Preview {
    let names = ["a.jpg", "a.mp4", "a.mp3", "a.pdf", "a.docx", "a.xlsx", "a.pptx", "a.txt", "a.json", "a.zip", "a.apk", "unknown"]
    HStack {
        FileIcon(entry: .init(name: "DCIM", kind: .folder, modified: 0, items: 3), isAtTop: true)
        FileIcon(entry: .init(name: "Empty", kind: .folder, modified: 0, items: 0))
        ForEach(names, id: \.self) { FileIcon(entry: .init(name: $0, kind: .file, modified: 0)) }
    }
    .padding(30)
}
