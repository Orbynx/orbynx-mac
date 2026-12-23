import CoreImage
import SwiftUI
import Testing
@testable import orbynx_mac

@Suite("QRCodeMatrix")
struct QRCodeMatrixTests {
    static let content = PairingPayloadTests.golden

    @Test func hasValidSymbolSizeAndFinderPatterns() throws {
        let matrix = try QRCodeMatrix(content: Self.content)
        TestLog.log("size = \(matrix.size) modules")
        #expect(matrix.size >= 21)
        #expect((matrix.size - 17) % 4 == 0)
        #expect(matrix.modules.count == matrix.size * matrix.size)

        // Each finder pattern: dark 7×7 ring, light ring, dark 3×3 eye.
        let last = matrix.size - 7
        for (ox, oy) in [(0, 0), (last, 0), (0, last)] {
            for i in 0..<7 {
                #expect(matrix[ox + i, oy] && matrix[ox + i, oy + 6])
                #expect(matrix[ox, oy + i] && matrix[ox + 6, oy + i])
            }
            #expect(!matrix[ox + 1, oy + 1] && !matrix[ox + 5, oy + 5])
            #expect(matrix[ox + 3, oy + 3])
        }
        // No finder pattern bottom-right, so the grid is not upside down.
        #expect(!matrix.isFinderModule(x: matrix.size - 1, y: matrix.size - 1))
        let bottomRightRing = (0..<7).allSatisfy {
            matrix[last + $0, last] && matrix[last + $0, last + 6] && matrix[last, last + $0] && matrix[last + 6, last + $0]
        }
        #expect(!bottomRightRing)
        // Timing patterns alternate between the finders.
        for i in 8..<(matrix.size - 8) {
            #expect(matrix[i, 6] == (i % 2 == 0))
            #expect(matrix[6, i] == (i % 2 == 0))
        }
    }

    @Test func isDeterministic() throws {
        #expect(try QRCodeMatrix(content: Self.content) == QRCodeMatrix(content: Self.content))
    }

    @Test func higherCorrectionNeedsMoreModules() throws {
        let low = try QRCodeMatrix(content: Self.content, correction: .low)
        let high = try QRCodeMatrix(content: Self.content, correction: .high)
        #expect(high.size > low.size)
    }

    @Test func rejectsContentTooLongForAQRCode() {
        #expect(throws: QRCodeError.encodingFailed) {
            try QRCodeMatrix(content: String(repeating: "x", count: 8_000))
        }
    }

    /// The styled rendering must still scan and give back the exact payload,
    /// with the darkest and the lightest color that a theme uses for it.
    @Test(arguments: [ThemePalette.obsidian.ink, ThemePalette.midnight.tones.onAccent])
    func styledRenderingScansBackToPayload(color: Color) throws {
        let matrix = try QRCodeMatrix(content: Self.content)
        let renderer = ImageRenderer(content: QRCodeView(matrix: matrix, color: color).frame(width: 320, height: 320))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)

        let detector = try #require(CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ))
        let features = detector.features(in: CIImage(cgImage: image)).compactMap { $0 as? CIQRCodeFeature }
        TestLog.log("decoded = \(features.first?.messageString ?? "<none>")")
        #expect(features.first?.messageString == Self.content)
    }
}
