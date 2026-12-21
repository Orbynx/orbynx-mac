import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// The module grid of a QR code, without its quiet zone.
///
/// Built with Core Image's standard QR encoder (ISO/IEC 18004), so any
/// conforming scanner, including Android's, reads it. Views draw the grid
/// themselves, which keeps styling separate from encoding.
nonisolated struct QRCodeMatrix: Equatable, Sendable {
    nonisolated enum Correction: String, Sendable {
        /// ~7% of the code can be damaged.
        case low = "L"
        /// ~15%.
        case medium = "M"
        /// ~25%. The default: it leaves room for rounded modules.
        case quartile = "Q"
        /// ~30%.
        case high = "H"
    }

    /// Modules per side.
    let size: Int
    /// Row-major; `true` is a dark module.
    let modules: [Bool]

    init(content: String, correction: Correction = .quartile) throws(QRCodeError) {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(content.utf8)
        filter.correctionLevel = correction.rawValue
        guard let output = filter.outputImage else { throw .encodingFailed }

        // One pixel per module.
        let context = CIContext(options: [.useSoftwareRenderer: true])
        guard let cgImage = context.createCGImage(output, from: output.extent) else {
            throw .encodingFailed
        }
        let (width, height) = (cgImage.width, cgImage.height)
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let bitmap = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            bitmap.interpolationQuality = .none
            bitmap.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { throw .encodingFailed }

        // Trim the quiet zone Core Image adds around the symbol.
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] < 128 {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        let side = maxX - minX + 1
        guard maxX >= 0, side == maxY - minY + 1, side >= 21, (side - 17) % 4 == 0 else {
            throw .encodingFailed
        }

        var modules = [Bool](repeating: false, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                modules[y * side + x] = pixels[(minY + y) * width + (minX + x)] < 128
            }
        }
        self.size = side
        self.modules = modules
    }

    subscript(x: Int, y: Int) -> Bool {
        guard (0..<size).contains(x), (0..<size).contains(y) else { return false }
        return modules[y * size + x]
    }

    /// Whether the module belongs to one of the three 7×7 finder patterns.
    func isFinderModule(x: Int, y: Int) -> Bool {
        let near = 0..<7, far = (size - 7)..<size
        return (near.contains(x) && near.contains(y))
            || (far.contains(x) && near.contains(y))
            || (near.contains(x) && far.contains(y))
    }
}

nonisolated enum QRCodeError: Error, Equatable, Sendable {
    /// The content could not be encoded (for example, it is too long).
    case encodingFailed
}

extension QRCodeError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .encodingFailed: "The QR code could not be generated."
        }
    }
}
