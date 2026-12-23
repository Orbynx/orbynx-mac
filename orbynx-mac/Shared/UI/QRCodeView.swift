import SwiftUI

/// Draws a `QRCodeMatrix` with rounded modules and rounded finder patterns.
///
/// Rounding stays within what scanners tolerate: data modules keep most of
/// their area, finder patterns keep their 1:1:3:1:1 proportions, and the
/// matrix is encoded at quartile error correction.
struct QRCodeView: View {
    let matrix: QRCodeMatrix
    /// Dark on white in every theme: many scanners can't read a light code.
    var color: Color = Theme.inkOnWhite
    /// Empty modules drawn around the symbol. The spec asks for 4; a white
    /// card around the view adds to this.
    var quietZone: Int = 2

    var body: some View {
        Canvas { context, canvasSize in
            let count = CGFloat(matrix.size + quietZone * 2)
            let module = floor(min(canvasSize.width, canvasSize.height) / count * 4) / 4
            let side = module * count
            let origin = CGPoint(
                x: (canvasSize.width - side) / 2 + module * CGFloat(quietZone),
                y: (canvasSize.height - side) / 2 + module * CGFloat(quietZone)
            )

            context.fill(Path(CGRect(origin: .zero, size: canvasSize)), with: .color(.white))

            var data = Path()
            let inset = module * 0.06
            for y in 0..<matrix.size {
                for x in 0..<matrix.size where matrix[x, y] && !matrix.isFinderModule(x: x, y: y) {
                    let rect = CGRect(
                        x: origin.x + CGFloat(x) * module,
                        y: origin.y + CGFloat(y) * module,
                        width: module,
                        height: module
                    ).insetBy(dx: inset, dy: inset)
                    data.addRoundedRect(in: rect, cornerSize: CGSize(width: module * 0.32, height: module * 0.32))
                }
            }
            context.fill(data, with: .color(color))

            for (fx, fy) in [(0, 0), (matrix.size - 7, 0), (0, matrix.size - 7)] {
                let outer = CGRect(
                    x: origin.x + CGFloat(fx) * module,
                    y: origin.y + CGFloat(fy) * module,
                    width: module * 7,
                    height: module * 7
                )
                var ring = Path(roundedRect: outer, cornerRadius: module * 2.1, style: .continuous)
                ring.addPath(Path(roundedRect: outer.insetBy(dx: module, dy: module), cornerRadius: module * 1.4, style: .continuous))
                context.fill(ring, with: .color(color), style: FillStyle(eoFill: true))
                let eye = outer.insetBy(dx: module * 2, dy: module * 2)
                context.fill(Path(roundedRect: eye, cornerRadius: module * 0.9, style: .continuous), with: .color(color))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Pairing QR code")
    }
}
