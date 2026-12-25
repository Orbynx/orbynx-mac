import CoreGraphics
import Foundation
import ImageIO
import OrbynxProtocol
import UniformTypeIdentifiers

/// An app's icon or the picture of a sender, ready to draw.
nonisolated struct NotificationPicture: Sendable {
    let image: CGImage
    /// Its main color, or `nil` if it is gray.
    let tint: Tint?

    nonisolated struct Tint: Equatable, Sendable {
        let red, green, blue: Double
    }

    /// Decodes it. The data comes from other apps on the phone, so anything but
    /// a small PNG is refused, before memory is taken for its pixels.
    init?(png: Data) {
        guard png.count <= NotificationImage.maxBytes,
              let source = CGImageSourceCreateWithData(png as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...NotificationImage.maxSize).contains(width), (1...NotificationImage.maxSize).contains(height),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        self.image = image
        tint = Self.tint(of: image)
    }

    /// The average color, in which strong colors count more.
    private static func tint(of image: CGImage) -> Tint? {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        guard isDrawn else { return nil }
        var (red, green, blue, total) = (0.0, 0.0, 0.0, 0.0)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let color = pixels[index..<index + 3].map { Double($0) / 255 }
            let weight = color.max()! - color.min()!
            red += color[0] * weight
            green += color[1] * weight
            blue += color[2] * weight
            total += weight
        }
        guard total > Double(size * size) * 0.04 else { return nil }
        return Tint(red: red / total, green: green / total, blue: blue / total)
    }
}
