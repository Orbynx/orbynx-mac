import CoreGraphics
import Foundation
import ImageIO
import OrbynxProtocol
import Synchronization
import UniformTypeIdentifiers

/// Turns what a phone sent into pictures. The content is untrusted, so its size
/// is checked before memory is taken for the pixels.
nonisolated enum PhotoDecoder {
    /// Larger than any screen, so that zooming in still shows more.
    static let maxSize = 5120
    private static let maxThumbnailSize = 1024
    /// Some phones take photos with 200 million.
    private static let maxPixels = 300_000_000

    /// Anything but a small JPEG is refused.
    @concurrent static func thumbnail(_ jpeg: Data) async -> CGImage? {
        guard let source = source(jpeg), CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              let (width, height) = size(source), max(width, height) <= maxThumbnailSize
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// The right way up, and at most `maxSize` wide and high.
    @concurrent static func original(_ data: Data) async -> CGImage? {
        guard let source = source(data), let (width, height) = size(source),
              !width.multipliedReportingOverflow(by: height).overflow, width * height <= maxPixels
        else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize,
        ] as CFDictionary)
    }

    private static func source(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    private static func size(_ source: CGImageSource) -> (width: Int, height: Int)? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { return nil }
        return (width, height)
    }
}

/// Takes a photo into memory while it arrives.
nonisolated final class PhotoBuffer: FileReceiver {
    static let maxBytes: Int64 = 200 << 20
    private let content = Mutex(Data())

    var data: Data { content.withLock { $0 } }

    func start(_ file: FileStart) throws(FileTransferError) {
        guard file.size <= Self.maxBytes else { throw .notSaved("This photo is too large to show here. You can still download it.") }
        content.withLock { $0.reserveCapacity(Int(file.size)) }
    }

    func write(_ bytes: Data) throws(FileTransferError) { content.withLock { $0.append(bytes) } }
}
