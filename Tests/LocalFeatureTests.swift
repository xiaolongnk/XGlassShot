import XCTest
import AppKit
@testable import CaptureCore

final class LocalFeatureTests: XCTestCase {
    @MainActor
    func testChineseAndEnglishTextCanBeRecognizedLocally() async throws {
        let image = NSImage(size: NSSize(width: 1200, height: 400))
        image.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1200, height: 400)).fill()
        ("截图目录和文件前缀\nGlassCap 2026" as NSString).draw(at: NSPoint(x: 60, y: 120), withAttributes: [
            .font: NSFont.systemFont(ofSize: 54, weight: .medium), .foregroundColor: NSColor.black
        ])
        image.unlockFocus()
        let cgImage = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ocr-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        try data.write(to: file)
        let text = try await OCRManager.shared.extractText(from: file)
        XCTAssertTrue(text.contains("截图目录和文件前缀"), "Chinese line was not recognized")
        XCTAssertTrue(text.contains("GlassCap 2026"), "English line was not recognized")
    }

    @MainActor
    func testBeautificationPreservesImageAndAddsBackground() throws {
        let image = NSImage(size: NSSize(width: 200, height: 100))
        image.lockFocus()
        NSColor.red.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 200, height: 100)).fill()
        image.unlockFocus()
        var options = BeautifulExportCompositor.Options()
        options.padding = 48
        let output = try XCTUnwrap(BeautifulExportCompositor.compose(image: image, options: options))
        let cgImage = try XCTUnwrap(output.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let sourceCG = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(cgImage.width, sourceCG.width + 96)
        XCTAssertEqual(cgImage.height, sourceCG.height + 96)
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        let center = try XCTUnwrap(bitmap.colorAt(x: cgImage.width / 2, y: cgImage.height / 2)?.usingColorSpace(.deviceRGB))
        let background = try XCTUnwrap(bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(center.redComponent, 0.9)
        XCTAssertLessThan(center.greenComponent, 0.1)
        XCTAssertLessThan(background.redComponent, 0.5)
        XCTAssertGreaterThan(background.alphaComponent, 0.99)
    }

    @MainActor
    func testStudioBackdropPresetsAndAmbientShadowComposeCleanly() throws {
        let studioPresets = BeautifulExportCompositor.Options.GradientPreset.studioPresets
        XCTAssertEqual(studioPresets.count, 6)
        XCTAssertEqual(BeautifulExportCompositor.Options.GradientPreset.allCases.count, 12)

        let image = NSImage(size: NSSize(width: 180, height: 120))
        image.lockFocus()
        NSColor(red: 0.12, green: 0.45, blue: 0.95, alpha: 1).setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 180, height: 120)).fill()
        image.unlockFocus()
        let sourceCG = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))

        for preset in studioPresets {
            XCTAssertFalse(preset.auroraOrbs.isEmpty, "\(preset.label) must define aurora orbs")
            var options = BeautifulExportCompositor.Options()
            options.backgroundStyle = .gradient(preset)
            options.padding = 40
            options.ambientShadowEnabled = true
            options.glassHighlightEnabled = true
            options.filmGrainEnabled = true

            let output = try XCTUnwrap(BeautifulExportCompositor.compose(image: image, options: options))
            let cgOut = try XCTUnwrap(output.cgImage(forProposedRect: nil, context: nil, hints: nil))
            XCTAssertEqual(cgOut.width, sourceCG.width + 80)
            XCTAssertEqual(cgOut.height, sourceCG.height + 80)

            let bitmap = NSBitmapImageRep(cgImage: cgOut)
            let corner = try XCTUnwrap(bitmap.colorAt(x: 2, y: 2)?.usingColorSpace(.deviceRGB))
            XCTAssertGreaterThan(corner.alphaComponent, 0.99)
        }
    }

    @MainActor
    func testPrivacyBlurGaussianAndPixelateObscureTargetRegionOnly() throws {
        // High-contrast checkerboard so blur & pixelate visibly average pixel values
        let width = 200
        let height = 200
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.white.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()
        NSColor.black.setFill()
        for row in 0..<20 {
            for col in 0..<20 where (row + col) % 2 == 0 {
                NSBezierPath(rect: NSRect(x: col * 10, y: row * 10, width: 10, height: 10)).fill()
            }
        }
        image.unlockFocus()

        let blurRect = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        for style in BeautifulExportCompositor.BlurStyle.allCases {
            let region = BeautifulExportCompositor.PrivacyBlurRect(
                normalizedRect: blurRect,
                style: style,
                intensity: 18
            )
            let result = try XCTUnwrap(BeautifulExportCompositor.applyPrivacyBlurs(to: image, regions: [region]))
            let cgResult = try XCTUnwrap(result.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let cgOrig = try XCTUnwrap(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            XCTAssertEqual(cgResult.width, cgOrig.width)
            XCTAssertEqual(cgResult.height, cgOrig.height)

            let outBmp = NSBitmapImageRep(cgImage: cgResult)
            let origBmp = NSBitmapImageRep(cgImage: cgOrig)

            // Measure aggregate difference across the target region (robust for both Gaussian & mosaic sampling)
            let startX = Int(Double(cgResult.width) * 0.25)
            let endX = Int(Double(cgResult.width) * 0.75)
            let startY = Int(Double(cgResult.height) * 0.25)
            let endY = Int(Double(cgResult.height) * 0.75)
            var changedSamples = 0
            var totalSamples = 0
            for y in stride(from: startY, to: endY, by: 4) {
                for x in stride(from: startX, to: endX, by: 4) {
                    let outPx = try XCTUnwrap(outBmp.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    let origPx = try XCTUnwrap(origBmp.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    totalSamples += 1
                    if abs(outPx.redComponent - origPx.redComponent) > 0.05 {
                        changedSamples += 1
                    }
                }
            }
            let changedRatio = Double(changedSamples) / Double(max(1, totalSamples))
            XCTAssertGreaterThan(changedRatio, 0.20, "\(style.rawValue) blur should alter >20% of target region pixels (got \(changedRatio))")

            // Corner pixel outside blur region must remain unchanged
            let outCorner = try XCTUnwrap(outBmp.colorAt(x: 4, y: 4)?.usingColorSpace(.deviceRGB))
            let origCorner = try XCTUnwrap(origBmp.colorAt(x: 4, y: 4)?.usingColorSpace(.deviceRGB))
            XCTAssertLessThan(abs(outCorner.redComponent - origCorner.redComponent), 0.02)
        }
    }

    @MainActor
    func testRetina2xPrivacyBlurCoordinateMappingMatchesCompositorPixels() throws {
        // Create a 2x Retina NSImage: 1000x600 points backed by 2000x1200 CGImage pixels
        let pixelW = 2000
        let pixelH = 1200
        let pointSize = NSSize(width: 1000, height: 600)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            XCTFail("Failed to allocate 2x bitmap")
            return
        }
        rep.size = pointSize
        let retinaImage = NSImage(size: pointSize)
        retinaImage.addRepresentation(rep)

        let sourcePixelSize = BeautifulExportCompositor.pixelSize(of: retinaImage)
        XCTAssertEqual(sourcePixelSize.width, CGFloat(pixelW), accuracy: 0.5)
        XCTAssertEqual(sourcePixelSize.height, CGFloat(pixelH), accuracy: 0.5)

        var options = BeautifulExportCompositor.Options()
        options.padding = 96
        let composited = try XCTUnwrap(BeautifulExportCompositor.compose(image: retinaImage, options: options))

        // Compositor operates in pixels: total = (2000 + 192, 1200 + 192) = (2192, 1392)
        XCTAssertEqual(composited.size.width, 2192, accuracy: 0.5)
        XCTAssertEqual(composited.size.height, 1392, accuracy: 0.5)

        // Simulate preview canvas fitting composited image at 0.25x scale -> (548, 348)
        let canvasFrame = CGRect(x: 0, y: 0, width: composited.size.width * 0.25, height: composited.size.height * 0.25)
        let padInCanvas = options.padding * 0.25
        let innerWInCanvas = CGFloat(pixelW) * 0.25
        let innerHInCanvas = CGFloat(pixelH) * 0.25

        // Drag a rect covering exact normalized [0.2, 0.3, 0.4, 0.5] of the inner screenshot
        let dragRect = CGRect(
            x: padInCanvas + 0.2 * innerWInCanvas,
            y: padInCanvas + 0.3 * innerHInCanvas,
            width: 0.4 * innerWInCanvas,
            height: 0.5 * innerHInCanvas
        )

        let norm = try XCTUnwrap(
            BeautifulExportCompositor.mapCanvasRectToImageNormalized(
                dragRect,
                canvasImageFrame: canvasFrame,
                sourcePixelSize: sourcePixelSize,
                padding: options.padding
            )
        )

        XCTAssertEqual(norm.origin.x, 0.2, accuracy: 0.001)
        XCTAssertEqual(norm.origin.y, 0.3, accuracy: 0.001)
        XCTAssertEqual(norm.size.width, 0.4, accuracy: 0.001)
        XCTAssertEqual(norm.size.height, 0.5, accuracy: 0.001)
    }

    @MainActor
    func testOntideSixStudioPresetsMatchPaletteOrderAndDarkDefault() throws {
        let studio = BeautifulExportCompositor.Options.GradientPreset.studioPresets
        XCTAssertEqual(studio.count, 6)
        XCTAssertEqual(
            studio.map(\.label),
            ["Morning Peach", "Mist Blue", "Sunset Glow", "Emerald Dew", "Lavender Haze", "Warm Ink"]
        )

        let defaults = BeautifulExportCompositor.Options()
        guard case .gradient(let defaultPreset) = defaults.backgroundStyle else {
            return XCTFail("Expected default backgroundStyle to be a gradient")
        }
        XCTAssertEqual(defaultPreset.label, "Warm Ink")
    }
}
