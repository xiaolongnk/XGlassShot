import XCTest
import CoreGraphics
@testable import CaptureCore

final class GlassCap24AnnotationTests: XCTestCase {
    // MARK: - Toolbar placement (pure clamping)

    func testToolbarPlacementNormalBelowSelectionCentered() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let selection = CGRect(x: 400, y: 200, width: 200, height: 150)
        let toolbar = AnnotationToolbarLayout.frame(for: selection, screenBounds: screen,
                                                    toolbarSize: CGSize(width: 560, height: 44))
        XCTAssertEqual(toolbar.minY, selection.maxY + AnnotationToolbarLayout.margin, accuracy: 0.01)
        XCTAssertEqual(toolbar.midX, selection.midX, accuracy: 0.01)
        XCTAssertEqual(toolbar.width, 560, accuracy: 0.01)
        XCTAssertEqual(toolbar.height, 44, accuracy: 0.01)
    }

    func testToolbarPlacementNearBottomFlipsAboveSelection() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let selection = CGRect(x: 400, y: 650, width: 200, height: 120)
        let toolbar = AnnotationToolbarLayout.frame(for: selection, screenBounds: screen,
                                                    toolbarSize: CGSize(width: 560, height: 44))
        XCTAssertEqual(toolbar.maxY, selection.minY - AnnotationToolbarLayout.margin, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(toolbar.minY, screen.minY + AnnotationToolbarLayout.margin)
    }

    func testToolbarPlacementFullScreenFallsBackInsideBottomEdge() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let toolbar = AnnotationToolbarLayout.frame(for: screen, screenBounds: screen,
                                                    toolbarSize: CGSize(width: 560, height: 44))
        XCTAssertEqual(toolbar.maxY, screen.maxY - AnnotationToolbarLayout.margin, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(toolbar.minY, screen.minY + AnnotationToolbarLayout.margin)
        XCTAssertGreaterThanOrEqual(toolbar.minX, screen.minX + AnnotationToolbarLayout.margin)
        XCTAssertLessThanOrEqual(toolbar.maxX, screen.maxX - AnnotationToolbarLayout.margin)
    }

    func testToolbarPlacementClampsHorizontalEdges() {
        let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let sizes = CGSize(width: 560, height: 44)
        let left = AnnotationToolbarLayout.frame(for: CGRect(x: 0, y: 100, width: 100, height: 100),
                                                 screenBounds: screen, toolbarSize: sizes)
        XCTAssertEqual(left.minX, screen.minX + AnnotationToolbarLayout.margin, accuracy: 0.01)

        let right = AnnotationToolbarLayout.frame(for: CGRect(x: 1150, y: 100, width: 50, height: 100),
                                                  screenBounds: screen, toolbarSize: sizes)
        XCTAssertEqual(right.maxX, screen.maxX - AnnotationToolbarLayout.margin, accuracy: 0.01)
    }

    // MARK: - Undo / clear / tool state

    func testEditorStateUndoClearAndToolColorWidth() {
        var state = AnnotationEditorState()
        XCTAssertNil(state.selectedTool)
        XCTAssertEqual(state.selectedColor, .red)
        XCTAssertEqual(state.strokeWidth, AnnotationStrokeWidth.medium.rawValue, accuracy: 0.001)
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(state.canClear)

        state.toggleTool(.rectangle)
        XCTAssertEqual(state.selectedTool, .rectangle)
        state.toggleTool(.arrow)
        XCTAssertEqual(state.selectedTool, .arrow)
        state.toggleTool(.arrow)
        XCTAssertNil(state.selectedTool)

        state.select(color: .amber)
        XCTAssertEqual(state.selectedColor, .amber)
        state.setStrokeWidth(AnnotationStrokeWidth.thick.rawValue)
        XCTAssertEqual(state.strokeWidth, 6.5, accuracy: 0.001)

        let first = CaptureAnnotation.rectangle(rect: CGRect(x: 1, y: 2, width: 30, height: 20),
                                                color: .red, lineWidth: 4)
        let second = CaptureAnnotation.ellipse(rect: CGRect(x: 10, y: 10, width: 40, height: 30),
                                               color: .blue, lineWidth: 4)
        let third = CaptureAnnotation.arrow(start: CGPoint(x: 5, y: 5), end: CGPoint(x: 60, y: 60),
                                            color: .green, lineWidth: 4)
        state.add(first)
        state.add(second)
        state.add(third)
        XCTAssertEqual(state.annotations.count, 3)
        XCTAssertTrue(state.canUndo)
        XCTAssertTrue(state.canClear)

        XCTAssertEqual(state.undo(), third)
        XCTAssertEqual(state.annotations, [first, second])
        state.undo()
        state.undo()
        XCTAssertTrue(state.annotations.isEmpty)
        XCTAssertNil(state.undo())

        state.add(first)
        state.add(second)
        state.clear()
        XCTAssertTrue(state.annotations.isEmpty)
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(state.canClear)
    }

    // MARK: - CoreGraphics burn-in renderer

    func testAllSixAnnotationTypesModifyPixelsAt1xAnd2x() throws {
        let scales: [CGFloat] = [1.0, 2.0]
        for scale in scales {
            let width = Int(200 * scale)
            let height = Int(150 * scale)
            let base = try makePatternImage(width: width, height: height)
            let basePixels = rgbaPixels(of: base)

            let annotations: [(String, CaptureAnnotation)] = [
                ("rectangle", .rectangle(rect: CGRect(x: 20, y: 20, width: 50, height: 30),
                                         color: .red, lineWidth: 4)),
                ("ellipse", .ellipse(rect: CGRect(x: 80, y: 20, width: 50, height: 35),
                                     color: .blue, lineWidth: 4)),
                ("arrow", .arrow(start: CGPoint(x: 20, y: 70), end: CGPoint(x: 80, y: 110),
                                 color: .green, lineWidth: 4)),
                ("freehand", .freehand(points: [CGPoint(x: 100, y: 70), CGPoint(x: 120, y: 85),
                                                CGPoint(x: 140, y: 75), CGPoint(x: 170, y: 105)],
                                       color: .amber, lineWidth: 4)),
                ("text", .text(origin: CGPoint(x: 20, y: 120), text: "Hi 2.4",
                               color: .amber, fontSize: 16)),
                ("mosaic", .mosaic(rect: CGRect(x: 120, y: 20, width: 50, height: 35), blockSize: 12))
            ]

            for (name, annotation) in annotations {
                let rendered = CaptureAnnotationRenderer.render(annotations: [annotation],
                                                                onto: base,
                                                                scaleFactor: scale)
                XCTAssertEqual(rendered.width, width, "\(name) width at \(scale)x")
                XCTAssertEqual(rendered.height, height, "\(name) height at \(scale)x")
                let stats = diffStats(before: basePixels, after: rgbaPixels(of: rendered), width: width, height: height)
                XCTAssertGreaterThan(stats.changedPixels, 0, "\(name) did not modify any pixels at \(scale)x")
            }

            let combined = CaptureAnnotationRenderer.render(annotations: annotations.map { $0.1 },
                                                            onto: base,
                                                            scaleFactor: scale)
            XCTAssertEqual(combined.width, width)
            let combinedStats = diffStats(before: basePixels, after: rgbaPixels(of: combined),
                                          width: width, height: height)
            XCTAssertGreaterThan(combinedStats.changedPixels, 0)
        }
    }

    func testRectangleCoordinateScalingMatches1xAnd2x() throws {
        let rect = CGRect(x: 20, y: 20, width: 60, height: 40)
        let annotation = CaptureAnnotation.rectangle(rect: rect, color: .red, lineWidth: 4)

        let base1x = try makeSolidImage(width: 200, height: 150)
        let out1x = CaptureAnnotationRenderer.render(annotations: [annotation], onto: base1x, scaleFactor: 1.0)
        let stats1x = diffStats(before: rgbaPixels(of: base1x), after: rgbaPixels(of: out1x), width: 200, height: 150)
        let bbox1x = try XCTUnwrap(stats1x.boundingBox)

        let base2x = try makeSolidImage(width: 400, height: 300)
        let out2x = CaptureAnnotationRenderer.render(annotations: [annotation], onto: base2x, scaleFactor: 2.0)
        let stats2x = diffStats(before: rgbaPixels(of: base2x), after: rgbaPixels(of: out2x), width: 400, height: 300)
        let bbox2x = try XCTUnwrap(stats2x.boundingBox)

        // Bounding boxes should scale by exactly 2x (within anti-aliasing tolerance).
        XCTAssertEqual(CGFloat(bbox2x.minX), CGFloat(bbox1x.minX) * 2, accuracy: 4)
        XCTAssertEqual(CGFloat(bbox2x.minY), CGFloat(bbox1x.minY) * 2, accuracy: 4)
        XCTAssertEqual(CGFloat(bbox2x.maxX), CGFloat(bbox1x.maxX) * 2, accuracy: 5)
        XCTAssertEqual(CGFloat(bbox2x.maxY), CGFloat(bbox1x.maxY) * 2, accuracy: 5)
        XCTAssertGreaterThan(stats2x.changedPixels, stats1x.changedPixels)
    }

    func testMosaicReducesHighFrequencyDetailAtExactTopLeftRect() throws {
        let base = try makeCheckerboardImage(width: 80, height: 80)
        // Deliberately off-center vertically so a top/bottom flip would be caught.
        let rect = CGRect(x: 8, y: 6, width: 48, height: 24)
        let res = CaptureAnnotationRenderer.render(
            annotations: [.mosaic(rect: rect, blockSize: 8)],
            onto: base,
            scaleFactor: 1.0
        )
        let before = rgbaPixels(of: base)
        let after = rgbaPixels(of: res)

        let beforeDetail = adjacentLumaDifference(in: before, width: 80, x: 8..<56, y: 6..<30)
        let afterDetail = adjacentLumaDifference(in: after, width: 80, x: 8..<56, y: 6..<30)
        XCTAssertGreaterThan(beforeDetail, 100)
        XCTAssertLessThan(afterDetail, beforeDetail * 0.25)

        // The vertically flipped region must still be crisp (no coordinate flip bug).
        let flippedDetail = adjacentLumaDifference(in: after, width: 80, x: 8..<56, y: 50..<74)
        XCTAssertGreaterThan(flippedDetail, 100)

        // Outside the mosaic rect stays untouched.
        let outside = diffStats(before: before, after: after, width: 80, height: 80,
                                region: CGRect(x: 0, y: 0, width: 80, height: 6))
        XCTAssertEqual(outside.changedPixels, 0)
    }

    func testDegenerateAnnotationsDoNotCrash() throws {
        let base = try makeSolidImage(width: 120, height: 90)
        let degenerate: [CaptureAnnotation] = [
            .rectangle(rect: .zero, color: .red, lineWidth: 3),
            .ellipse(rect: CGRect(x: 10, y: 10, width: -20, height: 5), color: .blue, lineWidth: 3),
            .arrow(start: CGPoint(x: 30, y: 30), end: CGPoint(x: 30, y: 30), color: .green, lineWidth: 3),
            .freehand(points: [], color: .amber, lineWidth: 3),
            .freehand(points: [CGPoint(x: 15, y: 15)], color: .red, lineWidth: 3),
            .text(origin: CGPoint(x: 10, y: 10), text: "   ", color: .amber, fontSize: 0),
            .mosaic(rect: CGRect(x: 150, y: 150, width: 20, height: 20), blockSize: 0)
        ]
        let output = CaptureAnnotationRenderer.render(annotations: degenerate, onto: base, scaleFactor: 2.0)
        XCTAssertEqual(output.width, 120)
        XCTAssertEqual(output.height, 90)
    }

    func testArrowGeometryProducesFilledHead() throws {
        let geometry = try XCTUnwrap(
            CaptureAnnotationRenderer.arrowGeometry(
                start: CGPoint(x: 10, y: 10),
                end: CGPoint(x: 110, y: 10),
                lineWidth: 4
            )
        )
        XCTAssertEqual(geometry.tip, CGPoint(x: 110, y: 10))
        XCTAssertLessThan(geometry.baseLeft.x, geometry.tip.x)
        XCTAssertNotEqual(geometry.baseLeft.y, geometry.baseRight.y)
        XCTAssertLessThan(geometry.shaftEnd.x, geometry.tip.x)
    }

    // MARK: - Test image helpers

    private func makeSolidImage(width: Int, height: Int) throws -> CGImage {
        let context = try makeContext(width: width, height: height)
        context.setFillColor(CGColor(red: 0.82, green: 0.86, blue: 0.90, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    private func makePatternImage(width: Int, height: Int) throws -> CGImage {
        let context = try makeContext(width: width, height: height)
        context.setFillColor(CGColor(red: 0.86, green: 0.88, blue: 0.92, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cell = max(2, width / 80)
        for y in stride(from: 0, to: height, by: cell) {
            for x in stride(from: 0, to: width, by: cell) {
                let light = ((x / cell) + (y / cell)) % 2 == 0
                let color = light
                    ? CGColor(red: 0.92, green: 0.95, blue: 0.98, alpha: 1)
                    : ((x / cell) % 5 == 0
                        ? CGColor(red: 0.95, green: 0.82, blue: 0.25, alpha: 1)
                        : CGColor(red: 0.16, green: 0.24, blue: 0.36, alpha: 1))
                context.setFillColor(color)
                context.fill(CGRect(x: x, y: y, width: cell, height: cell))
            }
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func makeCheckerboardImage(width: Int, height: Int) throws -> CGImage {
        let context = try makeContext(width: width, height: height)
        for y in 0..<height {
            for x in 0..<width {
                let light = (x + y) % 2 == 0
                context.setFillColor(CGColor(red: light ? 1 : 0, green: light ? 1 : 0, blue: light ? 1 : 0, alpha: 1))
                context.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func makeContext(width: Int, height: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
    }

    private func rgbaPixels(of image: CGImage) -> [UInt8] {
        let width = image.width
        let height = image.height
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pointer = context.data!.assumingMemoryBound(to: UInt8.self)
        return Array(UnsafeBufferPointer(start: pointer, count: width * height * 4))
    }

    private struct PixelDiffStats {
        let changedPixels: Int
        let boundingBox: CGRect?
    }

    private func diffStats(
        before: [UInt8],
        after: [UInt8],
        width: Int,
        height: Int,
        region: CGRect? = nil
    ) -> PixelDiffStats {
        let bounds = region ?? CGRect(x: 0, y: 0, width: width, height: height)
        let minX = Int(bounds.minX)
        let maxX = min(Int(bounds.maxX), width)
        let minY = Int(bounds.minY)
        let maxY = min(Int(bounds.maxY), height)
        var count = 0
        var changedMinX = Int.max
        var changedMinY = Int.max
        var changedMaxX = Int.min
        var changedMaxY = Int.min
        guard minX < maxX, minY < maxY, before.count >= width * height * 4, after.count >= width * height * 4 else {
            return PixelDiffStats(changedPixels: 0, boundingBox: nil)
        }
        for y in minY..<maxY {
            for x in minX..<maxX {
                let index = (y * width + x) * 4
                let changed = abs(Int(before[index]) - Int(after[index])) > 2
                    || abs(Int(before[index + 1]) - Int(after[index + 1])) > 2
                    || abs(Int(before[index + 2]) - Int(after[index + 2])) > 2
                if changed {
                    count += 1
                    changedMinX = min(changedMinX, x)
                    changedMinY = min(changedMinY, y)
                    changedMaxX = max(changedMaxX, x)
                    changedMaxY = max(changedMaxY, y)
                }
            }
        }
        let box: CGRect? = count > 0
            ? CGRect(x: changedMinX, y: changedMinY,
                     width: changedMaxX - changedMinX + 1, height: changedMaxY - changedMinY + 1)
            : nil
        return PixelDiffStats(changedPixels: count, boundingBox: box)
    }

    private func adjacentLumaDifference(in pixels: [UInt8], width: Int, x range: Range<Int>, y yRange: Range<Int>) -> Double {
        var total = 0.0
        var samples = 0
        for y in yRange {
            for x in range where x + 1 < width {
                let i = (y * width + x) * 4
                let j = i + 4
                let lumaI = 0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])
                let lumaJ = 0.299 * Double(pixels[j]) + 0.587 * Double(pixels[j + 1]) + 0.114 * Double(pixels[j + 2])
                total += abs(lumaI - lumaJ)
                samples += 1
            }
        }
        return samples > 0 ? total / Double(samples) : 0
    }
}
