import XCTest
import CoreGraphics
@testable import CaptureCore

final class GlassCap26PostCaptureAnnotationTests: XCTestCase {
    func testDefaultStateIsHiddenAndSupportsToggleToolColorWidth() {
        var state = PostCaptureAnnotationState()
        XCTAssertFalse(state.isOpen)
        XCTAssertFalse(state.hasAnnotations)
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(state.canClear)
        XCTAssertEqual(state.selectedTool, .arrow)
        XCTAssertEqual(state.selectedColor, .red)
        XCTAssertEqual(state.strokeWidth, AnnotationStrokeWidth.medium.rawValue, accuracy: 0.001)

        // All 6 required tools & colors exist
        XCTAssertEqual(PostCaptureAnnotationState.supportedTools,
                       [.arrow, .line, .rectangle, .ellipse, .freehand, .text])
        XCTAssertEqual(AnnotationColor.allCases.count, 6)
        XCTAssertTrue(AnnotationColor.allCases.contains(.white))
        XCTAssertTrue(AnnotationColor.allCases.contains(.black))

        state.toggleOpen()
        XCTAssertTrue(state.isOpen)
        state.select(tool: .line)
        XCTAssertEqual(state.selectedTool, .line)
        state.select(tool: .ellipse)
        XCTAssertEqual(state.selectedTool, .ellipse)
        state.select(color: .white)
        XCTAssertEqual(state.selectedColor, .white)
        state.select(color: .black)
        XCTAssertEqual(state.selectedColor, .black)
        state.setStrokeWidth(AnnotationStrokeWidth.thin.rawValue)
        XCTAssertEqual(state.strokeWidth, 2.5, accuracy: 0.001)

        // Mosaic is excluded from post-capture toolbar
        state.select(tool: .mosaic)
        XCTAssertEqual(state.selectedTool, .ellipse)

        state.toggleOpen()
        XCTAssertFalse(state.isOpen)
    }

    func testUndoAndClear() {
        var state = PostCaptureAnnotationState()
        let line = CaptureAnnotation.line(
            start: CGPoint(x: 0.1, y: 0.2),
            end: CGPoint(x: 0.8, y: 0.2),
            color: .green,
            lineWidth: 4
        )
        let arrow = CaptureAnnotation.arrow(
            start: CGPoint(x: 0.2, y: 0.7),
            end: CGPoint(x: 0.6, y: 0.4),
            color: .amber,
            lineWidth: 4
        )
        state.add(line)
        state.add(arrow)
        XCTAssertTrue(state.hasAnnotations)
        XCTAssertTrue(state.canUndo)
        XCTAssertTrue(state.canClear)

        XCTAssertEqual(state.undo(), arrow)
        XCTAssertEqual(state.annotations, [line])
        state.clear()
        XCTAssertFalse(state.hasAnnotations)
        XCTAssertNil(state.undo())
    }

    func testNormalizedCoordinateMappingAndClamping() {
        let fitted = PostCaptureAnnotationState.fittedImageRect(
            imageSize: CGSize(width: 1000, height: 500),
            in: CGSize(width: 500, height: 500)
        )
        XCTAssertEqual(fitted.width, 500, accuracy: 0.01)
        XCTAssertEqual(fitted.height, 250, accuracy: 0.01)
        XCTAssertEqual(fitted.minY, 125, accuracy: 0.01)

        let center = PostCaptureAnnotationState.normalizedPoint(CGPoint(x: 250, y: 250), in: fitted)
        XCTAssertEqual(center.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(center.y, 0.5, accuracy: 0.001)

        let clampedLow = PostCaptureAnnotationState.normalizedPoint(CGPoint(x: -40, y: 10), in: fitted)
        XCTAssertEqual(clampedLow, CGPoint(x: 0, y: 0))

        let clampedHigh = PostCaptureAnnotationState.normalizedPoint(CGPoint(x: 900, y: 900), in: fitted)
        XCTAssertEqual(clampedHigh, CGPoint(x: 1, y: 1))
    }

    func testRenderNormalizedBakesAllShapesAtFullNativeResolution() throws {
        let sizes = [CGSize(width: 320, height: 240), CGSize(width: 640, height: 480)]
        let annotations: [(String, CaptureAnnotation)] = [
            ("arrow", .arrow(start: CGPoint(x: 0.1, y: 0.8), end: CGPoint(x: 0.4, y: 0.5), color: .red, lineWidth: 4)),
            ("line", .line(start: CGPoint(x: 0.1, y: 0.2), end: CGPoint(x: 0.85, y: 0.2), color: .green, lineWidth: 4)),
            ("rectangle", .rectangle(rect: CGRect(x: 0.15, y: 0.3, width: 0.3, height: 0.25), color: .amber, lineWidth: 4)),
            ("ellipse", .ellipse(rect: CGRect(x: 0.55, y: 0.3, width: 0.3, height: 0.25), color: .blue, lineWidth: 4)),
            ("freehand", .freehand(points: [
                CGPoint(x: 0.2, y: 0.7), CGPoint(x: 0.35, y: 0.65),
                CGPoint(x: 0.5, y: 0.75), CGPoint(x: 0.7, y: 0.68)
            ], color: .white, lineWidth: 4)),
            ("text", .text(origin: CGPoint(x: 0.2, y: 0.82), text: "2.6 OK", color: .black, fontSize: 16))
        ]

        for size in sizes {
            let w = Int(size.width)
            let h = Int(size.height)
            let base = try makeBaseImage(width: w, height: h)
            let basePixels = rgbaPixels(of: base)

            for (label, annotation) in annotations {
                let baked = CaptureAnnotationRenderer.renderNormalized(annotations: [annotation], onto: base)
                XCTAssertEqual(baked.width, w, "\(label) should preserve native width")
                XCTAssertEqual(baked.height, h, "\(label) should preserve native height")
                let changed = changedPixelCount(before: basePixels, after: rgbaPixels(of: baked))
                XCTAssertGreaterThan(changed, 0, "\(label) did not modify pixels at \(w)x\(h)")
            }
        }
    }

    // MARK: - Helpers

    private func makeBaseImage(width: Int, height: Int) throws -> CGImage {
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.55, green: 0.60, blue: 0.68, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func rgbaPixels(of image: CGImage) -> [UInt8] {
        let w = image.width
        let h = image.height
        let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let ptr = ctx.data!.assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: ptr, count: w * h * 4))
    }

    private func changedPixelCount(before: [UInt8], after: [UInt8]) -> Int {
        var count = 0
        for i in stride(from: 0, to: min(before.count, after.count), by: 4) {
            if abs(Int(before[i]) - Int(after[i])) > 2
                || abs(Int(before[i + 1]) - Int(after[i + 1])) > 2
                || abs(Int(before[i + 2]) - Int(after[i + 2])) > 2 {
                count += 1
            }
        }
        return count
    }
}
