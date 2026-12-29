import XCTest
import CoreGraphics
import Foundation
@testable import xglassshot

final class WindowGeometryTests: XCTestCase {
    private func candidate(id: Int, app: String, title: String = "",
                           x: Int = 0, y: Int = 0, w: Int = 800, h: Int = 600,
                           layer: Int = 0, order: Int = 0, pid: Int = 123) -> WindowCandidate {
        WindowCandidate(
            record: WindowRecord(window_id: id, app: app, title: title,
                                 x: x, y: y, width: w, height: h, pid: pid),
            layer: layer,
            order: order
        )
    }

    func testEligibilityFiltersLayerBoundsAndOwner() {
        let all = [
            candidate(id: 1, app: "HappyDiary", w: 1000, h: 700, order: 0),
            candidate(id: 2, app: "Dock", layer: 20, order: 1),
            candidate(id: 3, app: "Hidden", w: 0, h: 100, order: 2),
            candidate(id: 4, app: "   ", order: 3),
            candidate(id: 5, app: "Ontide", order: 4, pid: 0)
        ]
        let listed = WindowMatcher.list(from: all)
        XCTAssertEqual(listed.map(\.window_id), [1])
    }

    func testAppMatchIsCaseInsensitiveSubstringAndPrefersLargestThenFrontmost() {
        let all = [
            candidate(id: 10, app: "ColorDrop Preview", w: 300, h: 200, order: 0),
            candidate(id: 11, app: "ColorDrop Studio", w: 1400, h: 900, order: 1),
            candidate(id: 12, app: "ColorDrop Editor", w: 1400, h: 900, order: 2),
            candidate(id: 13, app: "ColorDrop", w: 100, h: 100, order: 3),
            candidate(id: 14, app: "ColorDrop", w: 4000, h: 4000, layer: 3, order: 4)
        ]
        XCTAssertEqual(WindowMatcher.match(app: "colordrop", in: all)?.window_id, 11)
        XCTAssertEqual(WindowMatcher.match(app: "  HAPPYDIARY ", in: all), nil)
        XCTAssertEqual(WindowMatcher.match(app: "happydiary", in: [candidate(id: 20, app: "HappyDiary", order: 0)])?.window_id, 20)
    }

    func testWindowIdMatchRequiresVisibleEligibleWindow() {
        let all = [
            candidate(id: 42, app: "HappyDiary", order: 0),
            candidate(id: 43, app: "Dock", layer: 20, order: 1)
        ]
        XCTAssertEqual(WindowMatcher.match(windowID: 42, in: all)?.window_id, 42)
        XCTAssertNil(WindowMatcher.match(windowID: 43, in: all))
        XCTAssertNil(WindowMatcher.match(windowID: 999, in: all))
    }

    func testPaddingGeometryExpandsAndTranslatesToDisplayLocal() {
        let window = CGRect(x: 100, y: 120, width: 800, height: 600)
        XCTAssertEqual(CaptureGeometry.expanded(window, padding: 48),
                       CGRect(x: 52, y: 72, width: 896, height: 696))

        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let local = CaptureGeometry.localRegion(window: window, screenGlobal: screen, padding: 96)
        XCTAssertEqual(local, CGRect(x: 4, y: 24, width: 992, height: 792))

        let clamped = CaptureGeometry.localRegion(window: CGRect(x: 0, y: 0, width: 100, height: 100),
                                                  screenGlobal: screen, padding: 48)
        XCTAssertEqual(clamped, CGRect(x: 0, y: 0, width: 148, height: 148))

        let padded = CaptureGeometry.paddedPixelSize(windowPixels: CGSize(width: 1600, height: 1200),
                                                     paddingPoints: 48, scale: 2)
        XCTAssertEqual(padded, CGSize(width: 1792, height: 1392))
    }

    func testQualityParsingAndLayoutTiers() {
        XCTAssertEqual(PixelQuality(cliValue: "low"), .low)
        XCTAssertEqual(PixelQuality(cliValue: "HIGH"), .high)
        XCTAssertEqual(PixelQuality(cliValue: "4k"), .ultra4k)
        XCTAssertNil(PixelQuality(cliValue: "8k"))

        let pixelSize = CGSize(width: 1600, height: 1200)

        let low = BeautifyLayout.plan(pixelSize: pixelSize, padding: 48, quality: .low)
        XCTAssertEqual(low.outputSize, CGSize(width: 800 + 96, height: 600 + 96))

        let high = BeautifyLayout.plan(pixelSize: pixelSize, padding: 48, quality: .high)
        XCTAssertEqual(high.outputSize, CGSize(width: 1600 + 192, height: 1200 + 192))

        let fourK = BeautifyLayout.plan(pixelSize: pixelSize, padding: 48, quality: .ultra4k)
        XCTAssertEqual(max(fourK.outputSize.width, fourK.outputSize.height), 3840)
        XCTAssertGreaterThanOrEqual(fourK.outputSize.width, 3840)
        XCTAssertEqual(fourK.outputSize.width / fourK.outputSize.height, 896.0 / 696.0, accuracy: 0.01)
    }
}

final class BackdropAndCompositorTests: XCTestCase {
    private func makeSyntheticWindow(width: Int = 640, height: Int = 420) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: 0, space: BackdropRenderer.colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: BackdropRenderer.colorSpace,
                                 components: [0.12, 0.45, 0.92, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(colorSpace: BackdropRenderer.colorSpace,
                                 components: [1, 1, 1, 1])!)
        ctx.fill(CGRect(x: 80, y: 120, width: 300, height: 40))
        return ctx.makeImage()!
    }

    func testAllCuratedPresetsRenderDistinctBackdrops() throws {
        var payloads: [String: Data] = [:]
        for preset in BackdropPreset.allCases {
            let image = try XCTUnwrap(BackdropRenderer.render(preset: preset, size: CGSize(width: 320, height: 200)))
            XCTAssertEqual(image.width, 320)
            XCTAssertEqual(image.height, 200)
            let data = try XCTUnwrap(ImageFile.pngData(for: image))
            XCTAssertGreaterThan(data.count, 500)
            payloads[preset.rawValue] = data
        }
        XCTAssertEqual(payloads.count, 5)
        XCTAssertEqual(Set(payloads.values).count, 5, "Each curated backdrop should render a distinct visual.")
    }

    func testBackdropAcceptsLocalWallpaperPath() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let wallpaper = dir.appendingPathComponent("wallpaper.png")
        let source = makeSyntheticWindow(width: 120, height: 80)
        try ImageFile.writePNG(source, to: wallpaper, overwrite: true)

        let rendered = try BackdropRenderer.render(spec: wallpaper.path, size: CGSize(width: 300, height: 200))
        XCTAssertEqual(rendered.width, 300)
        XCTAssertEqual(rendered.height, 200)

        XCTAssertThrowsError(try BackdropRenderer.render(spec: "not-a-preset-or-file", size: CGSize(width: 10, height: 10)))
    }

    func testBeautifyCompositesAllFiveBackdropsAtAllQualityTiers() throws {
        let window = makeSyntheticWindow()
        for preset in BackdropPreset.allCases {
            for quality in PixelQuality.allCases {
                let plan = BeautifyLayout.plan(pixelSize: CGSize(width: window.width, height: window.height),
                                               padding: 48, quality: quality)
                let backdrop = try XCTUnwrap(BackdropRenderer.render(preset: preset, size: plan.outputSize))
                let composed = try XCTUnwrap(ImageCompositor.compose(window: window, backdrop: backdrop,
                                                                     padding: 48, quality: quality))
                XCTAssertEqual(composed.width, Int(plan.outputSize.width))
                XCTAssertEqual(composed.height, Int(plan.outputSize.height))
                if quality == .ultra4k {
                    XCTAssertGreaterThanOrEqual(max(composed.width, composed.height), 3840)
                }
            }
        }
    }

    func testLowHighAnd4KOutputDimensionsAndPngExport() throws {
        let window = makeSyntheticWindow(width: 800, height: 600)
        let padding: CGFloat = 96

        let lowPlan = BeautifyLayout.plan(pixelSize: CGSize(width: 800, height: 600), padding: padding, quality: .low)
        let lowBackdrop = BackdropRenderer.render(preset: .peach, size: lowPlan.outputSize)
        let low = try XCTUnwrap(ImageCompositor.compose(window: window, backdrop: lowBackdrop, padding: padding, quality: .low))
        XCTAssertEqual(low.width, 400 + 192)
        XCTAssertEqual(low.height, 300 + 192)

        let highPlan = BeautifyLayout.plan(pixelSize: CGSize(width: 800, height: 600), padding: padding, quality: .high)
        let highBackdrop = BackdropRenderer.render(preset: .ocean, size: highPlan.outputSize)
        let high = try XCTUnwrap(ImageCompositor.compose(window: window, backdrop: highBackdrop, padding: padding, quality: .high))
        XCTAssertEqual(high.width, 800 + 384)
        XCTAssertEqual(high.height, 600 + 384)

        let fourKPlan = BeautifyLayout.plan(pixelSize: CGSize(width: 800, height: 600), padding: padding, quality: .ultra4k)
        let fourKBackdrop = BackdropRenderer.render(preset: .aurora, size: fourKPlan.outputSize)
        let fourK = try XCTUnwrap(ImageCompositor.compose(window: window, backdrop: fourKBackdrop, padding: padding, quality: .ultra4k))
        XCTAssertGreaterThanOrEqual(max(fourK.width, fourK.height), 3840)
        XCTAssertEqual(max(fourK.width, fourK.height), 3840)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let out = dir.appendingPathComponent("composed-4k.png")
        try ImageFile.writePNG(fourK, to: out, overwrite: true)
        let reloaded = try ImageFile.load(out.path)
        XCTAssertEqual(reloaded.width, fourK.width)
        XCTAssertEqual(reloaded.height, fourK.height)
    }

    func testTransparentPaddingCompositingWithoutBackdrop() throws {
        let window = makeSyntheticWindow(width: 400, height: 300)
        let composed = try XCTUnwrap(ImageCompositor.compose(window: window, backdrop: nil,
                                                             padding: 24, quality: .high))
        XCTAssertEqual(composed.width, 400 + 96)
        XCTAssertEqual(composed.height, 300 + 96)
    }
}

final class CapabilitiesV2Tests: XCTestCase {
    func testCapabilitiesIncludesAllNewCommandsOptionsAndQualityTiers() throws {
        let data = Data(CapabilitiesCommand.jsonString().utf8)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(root["schema_version"])

        let commands = try XCTUnwrap(root["commands"] as? [[String: Any]])
        let byName = Dictionary(uniqueKeysWithValues: commands.compactMap { command -> (String, [String: Any])? in
            guard let name = command["name"] as? String else { return nil }
            return (name, command)
        })

        for name in ["screens", "windows", "screenshot", "record start", "record stop", "beautify", "ocr"] {
            XCTAssertNotNil(byName[name], "Missing capability command: \(name)")
        }

        let screenshotOptions = Set(try XCTUnwrap(byName["screenshot"]?["options"] as? [String]))
        for option in ["--screen", "--region", "--app", "--window-id", "--padding", "--backdrop", "--quality", "--output"] {
            XCTAssertTrue(screenshotOptions.contains(option), "screenshot missing option \(option)")
        }

        let recordOptions = Set(try XCTUnwrap(byName["record start"]?["options"] as? [String]))
        for option in ["--app", "--window-id", "--padding", "--quality"] {
            XCTAssertTrue(recordOptions.contains(option), "record start missing option \(option)")
        }

        let beautifyOptions = Set(try XCTUnwrap(byName["beautify"]?["options"] as? [String]))
        for option in ["--backdrop", "--padding", "--quality", "--output"] {
            XCTAssertTrue(beautifyOptions.contains(option), "beautify missing option \(option)")
        }

        let notes = (root["notes"] as? [String] ?? []).joined(separator: "\n")
        XCTAssertTrue(notes.contains("4k"))
        XCTAssertTrue(notes.contains("peach"))
        XCTAssertTrue(notes.contains("aurora"))
        XCTAssertTrue(notes.contains("ocean"))
        XCTAssertTrue(notes.contains("midnight"))
        XCTAssertTrue(notes.contains("slate"))
        XCTAssertTrue(notes.contains("windows"))
        XCTAssertTrue(notes.contains("ocr"))
    }
}
