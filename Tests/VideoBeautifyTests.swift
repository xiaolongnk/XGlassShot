import XCTest
import AVFoundation
import CoreGraphics
import ImageIO
@testable import CaptureCore

final class VideoBeautifyMathTests: XCTestCase {

    // MARK: - Canvas sizing

    func testCanvasSizesAcrossAspectsAndPresets() {
        let source = CGSize(width: 1600, height: 900)

        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .wide, preset: .master, sourceSize: source),
                       CGSize(width: 1920, height: 1080))
        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .wide, preset: .social, sourceSize: source),
                       CGSize(width: 1280, height: 720))
        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .wide, preset: .gif, sourceSize: source),
                       CGSize(width: 640, height: 360))

        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .vertical, preset: .master, sourceSize: source),
                       CGSize(width: 1080, height: 1920))
        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .vertical, preset: .social, sourceSize: source),
                       CGSize(width: 720, height: 1280))
        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .vertical, preset: .gif, sourceSize: source),
                       CGSize(width: 360, height: 640))

        // Original keeps source resolution for master and caps long edge for social/gif.
        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .original, preset: .master, sourceSize: source),
                       source)
        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .original, preset: .social, sourceSize: CGSize(width: 2560, height: 1440)),
                       CGSize(width: 1280, height: 720))
        XCTAssertEqual(VideoBeautifyMath.canvasSize(aspect: .original, preset: .gif, sourceSize: CGSize(width: 1000, height: 500)),
                       CGSize(width: 640, height: 320))
        // Even dimensions preserved for odd inputs.
        let odd = VideoBeautifyMath.canvasSize(aspect: .original, preset: .master, sourceSize: CGSize(width: 801, height: 601))
        XCTAssertEqual(Int(odd.width) % 2, 0)
        XCTAssertEqual(Int(odd.height) % 2, 0)
    }

    // MARK: - Framing geometry

    func testPlanFramesWindowCenteredWithPaddingAndAspectFit() {
        let source = CGSize(width: 1600, height: 900)
        for aspect in VideoAspect.allCases {
            for preset in VideoExportPreset.allCases {
                let plan = VideoBeautifyMath.plan(sourceSize: source, aspect: aspect, preset: preset)
                let canvas = plan.outputSize
                XCTAssertGreaterThan(canvas.width, 0)
                XCTAssertGreaterThan(canvas.height, 0)

                // Window stays inside balanced padding.
                XCTAssertGreaterThanOrEqual(plan.windowRect.minX, plan.padding - 0.001)
                XCTAssertGreaterThanOrEqual(plan.windowRect.minY, plan.padding - 0.001)
                XCTAssertLessThanOrEqual(plan.windowRect.maxX, canvas.width - plan.padding + 0.001)
                XCTAssertLessThanOrEqual(plan.windowRect.maxY, canvas.height - plan.padding + 0.001)

                // Centered.
                XCTAssertEqual(plan.windowRect.midX, canvas.width / 2, accuracy: 0.01)
                XCTAssertEqual(plan.windowRect.midY, canvas.height / 2, accuracy: 0.01)

                // Source aspect ratio preserved.
                XCTAssertEqual(plan.windowRect.width / plan.windowRect.height,
                               source.width / source.height, accuracy: 0.002)

                // Rounded corners, soft shadow, positive hairline.
                XCTAssertGreaterThan(plan.cornerRadius, 0)
                XCTAssertLessThanOrEqual(plan.cornerRadius, min(plan.windowRect.width, plan.windowRect.height) / 2)
                XCTAssertGreaterThan(plan.shadowBlur, 0)
                XCTAssertLessThan(plan.shadowOffset.height, 0)
                XCTAssertGreaterThan(plan.hairlineWidth, 0)
                XCTAssertGreaterThan(plan.shadowOpacity, 0)
            }
        }
    }

    func testPlanUsesAvailableHeightForVeryWideSource() {
        // Ultra-wide 3:1 source inside 9:16 vertical canvas must fit by width.
        let plan = VideoBeautifyMath.plan(sourceSize: CGSize(width: 2400, height: 800),
                                          aspect: .vertical, preset: .master)
        XCTAssertEqual(plan.outputSize, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(plan.windowRect.width, 1080 - plan.padding * 2, accuracy: 0.01)
        XCTAssertEqual(plan.windowRect.height, plan.windowRect.width / 3, accuracy: 0.01)
    }

    // MARK: - Trim clamping & validation

    func testTrimRangeClampsAndValidates() throws {
        let full = try VideoBeautifyMath.resolveTrimRange(duration: 10, trimStart: nil, trimEnd: nil)
        XCTAssertEqual(full.lowerBound, 0)
        XCTAssertEqual(full.upperBound, 10)

        let trimmed = try VideoBeautifyMath.resolveTrimRange(duration: 10, trimStart: 1.5, trimEnd: 6.25)
        XCTAssertEqual(trimmed.lowerBound, 1.5)
        XCTAssertEqual(trimmed.upperBound, 6.25)

        // Out-of-range values clamp into the media bounds.
        let clampedLow = try VideoBeautifyMath.resolveTrimRange(duration: 10, trimStart: -3, trimEnd: 4)
        XCTAssertEqual(clampedLow.lowerBound, 0)
        XCTAssertEqual(clampedLow.upperBound, 4)

        let clampedHigh = try VideoBeautifyMath.resolveTrimRange(duration: 10, trimStart: 7, trimEnd: 99)
        XCTAssertEqual(clampedHigh.lowerBound, 7)
        XCTAssertEqual(clampedHigh.upperBound, 10)

        // Invalid ranges throw.
        XCTAssertThrowsError(try VideoBeautifyMath.resolveTrimRange(duration: 10, trimStart: 5, trimEnd: 5)) { error in
            XCTAssertEqual(error as? VideoBeautifyError, .invalidTrimRange)
        }
        XCTAssertThrowsError(try VideoBeautifyMath.resolveTrimRange(duration: 10, trimStart: 8, trimEnd: 4))
        XCTAssertThrowsError(try VideoBeautifyMath.resolveTrimRange(duration: 10, trimStart: 10.5, trimEnd: 11))
        XCTAssertThrowsError(try VideoBeautifyMath.resolveTrimRange(duration: 0, trimStart: nil, trimEnd: nil)) { error in
            XCTAssertEqual(error as? VideoBeautifyError, .noVideoTrack)
        }
    }

    // MARK: - Social (< 3 MB) bitrate

    func testSocialTargetBitrateStaysUnderThreeMegabytes() {
        for duration in [1.0, 3.0, 10.0, 30.0, 60.0, 120.0] {
            for hasAudio in [false, true] {
                let bitrate = VideoBeautifyMath.socialTargetBitrate(duration: duration, hasAudio: hasAudio)
                let audioBits = hasAudio ? Double(VideoBeautifyMath.socialAudioBitrate) * duration : 0
                let estimatedBytes = (Double(bitrate) * duration + audioBits) / 8.0
                XCTAssertLessThan(estimatedBytes, 3_000_000, "duration \(duration), audio \(hasAudio)")
                XCTAssertGreaterThanOrEqual(bitrate, VideoBeautifyMath.socialMinimumVideoBitrate)
                XCTAssertLessThanOrEqual(bitrate, VideoBeautifyMath.socialMaximumVideoBitrate)
            }
        }
    }

    func testSocialBitrateDecreasesWithDurationAndAudio() {
        let short = VideoBeautifyMath.socialTargetBitrate(duration: 5, hasAudio: false)
        let medium = VideoBeautifyMath.socialTargetBitrate(duration: 20, hasAudio: false)
        let long = VideoBeautifyMath.socialTargetBitrate(duration: 60, hasAudio: false)
        XCTAssertGreaterThan(short, medium)
        XCTAssertGreaterThan(medium, long)

        let silent = VideoBeautifyMath.socialTargetBitrate(duration: 15, hasAudio: false)
        let withAudio = VideoBeautifyMath.socialTargetBitrate(duration: 15, hasAudio: true)
        XCTAssertLessThan(withAudio, silent)

        // Extremely short clips cap at the maximum bitrate.
        XCTAssertEqual(VideoBeautifyMath.socialTargetBitrate(duration: 0.05, hasAudio: false),
                       VideoBeautifyMath.socialMaximumVideoBitrate)
    }

    func testMasterBitrateScalesWithResolutionAndFrameRate() {
        let hd30 = VideoBeautifyMath.masterBitrate(outputSize: CGSize(width: 1920, height: 1080), frameRate: 30)
        let hd60 = VideoBeautifyMath.masterBitrate(outputSize: CGSize(width: 1920, height: 1080), frameRate: 60)
        let hd720 = VideoBeautifyMath.masterBitrate(outputSize: CGSize(width: 1280, height: 720), frameRate: 30)
        XCTAssertGreaterThan(hd60, hd30)
        XCTAssertGreaterThan(hd30, hd720)
        XCTAssertGreaterThanOrEqual(hd720, 3_000_000)
        XCTAssertLessThanOrEqual(hd60, 40_000_000)
    }

    func testGIFFrameSamplingCoversTrimmedRange() {
        let times = VideoBeautifyMath.gifSampleTimes(start: 1.0, end: 2.0)
        XCTAssertEqual(times.count, 15)
        XCTAssertEqual(times.first ?? 0, 1.0, accuracy: 0.0001)
        XCTAssertLessThan(times.last ?? 0, 2.0)
        XCTAssertEqual(times[1] - times[0], 1.0 / 15.0, accuracy: 0.0001)

        let tiny = VideoBeautifyMath.gifSampleTimes(start: 0, end: 0.01)
        XCTAssertEqual(tiny.count, 1)
        XCTAssertTrue(VideoBeautifyMath.gifSampleTimes(start: 2, end: 1).isEmpty)
    }

    func testParsingHelpersAndFPSNormalization() {
        XCTAssertEqual(VideoBackdrop(cliValue: "PEACH"), .peach)
        XCTAssertEqual(VideoBackdrop(cliValue: "clean"), .clean)
        XCTAssertEqual(VideoBackdrop(cliValue: "OBSIDIAN"), .obsidian)
        XCTAssertEqual(VideoBackdrop(cliValue: "sunset"), .sunset)
        XCTAssertEqual(VideoBackdrop(cliValue: "sage"), .sage)
        XCTAssertEqual(VideoBackdrop(cliValue: "lavender"), .lavender)
        XCTAssertEqual(VideoBackdrop(cliValue: "cream"), .cream)
        XCTAssertEqual(VideoBackdrop(cliValue: "mesh-indigo"), .meshIndigo)
        XCTAssertEqual(VideoBackdrop(cliValue: "mesh_indigo"), .meshIndigo)
        XCTAssertEqual(VideoBackdrop(cliValue: "MESHINDIGO"), .meshIndigo)
        XCTAssertNil(VideoBackdrop(cliValue: "neon"))
        XCTAssertEqual(VideoBackdrop.allCases.count, 12)
        XCTAssertEqual(VideoBackdrop.allCases.map(\.rawValue), [
            "clean", "aurora", "peach", "obsidian", "ocean", "midnight", "slate",
            "sunset", "sage", "lavender", "cream", "mesh-indigo"
        ])
        for preset in VideoBackdrop.allCases {
            XCTAssertGreaterThanOrEqual(preset.swatchHexColors.count, 3, "swatch stops missing for \(preset.rawValue)")
        }

        XCTAssertEqual(VideoAspect(cliValue: "16:9"), .wide)
        XCTAssertEqual(VideoAspect(cliValue: "9:16"), .vertical)
        XCTAssertEqual(VideoAspect(cliValue: "original"), .original)
        XCTAssertNil(VideoAspect(cliValue: "4:3"))

        XCTAssertEqual(VideoExportPreset(cliValue: "master"), .master)
        XCTAssertEqual(VideoExportPreset(cliValue: "social"), .social)
        XCTAssertEqual(VideoExportPreset(cliValue: "gif"), .gif)
        XCTAssertNil(VideoExportPreset(cliValue: "ultra"))

        XCTAssertEqual(VideoBeautifyMath.normalizedFPS(1), 15)
        XCTAssertEqual(VideoBeautifyMath.normalizedFPS(60), 60)
        XCTAssertEqual(VideoBeautifyMath.normalizedFPS(240), 60)
    }
}

final class VideoBeautifyRendererTests: XCTestCase {

    private func makeSyntheticWindow(width: Int = 320, height: Int = 200) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: 0, space: VideoBackdropRenderer.colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: VideoBackdropRenderer.colorSpace,
                                 components: [0.15, 0.5, 0.9, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func pixelFingerprint(of image: CGImage) -> [UInt8] {
        let width = 8
        let height = 8
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        buffer.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(data: raw.baseAddress, width: width, height: height,
                                   bitsPerComponent: 8, bytesPerRow: width * 4,
                                   space: VideoBackdropRenderer.colorSpace,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
        return buffer
    }

    func testAllStudioBackdropsRenderDistinctly() throws {
        var fingerprints: [VideoBackdrop: [UInt8]] = [:]
        for preset in VideoBackdrop.allCases {
            let image = try XCTUnwrap(VideoBackdropRenderer.render(preset: preset, size: CGSize(width: 320, height: 180)))
            XCTAssertEqual(image.width, 320)
            XCTAssertEqual(image.height, 180)
            let fingerprint = pixelFingerprint(of: image)
            XCTAssertTrue(fingerprint.contains { $0 != 0 })
            fingerprints[preset] = fingerprint
        }
        XCTAssertEqual(fingerprints.count, VideoBackdrop.allCases.count)
        XCTAssertEqual(VideoBackdrop.allCases.count, 12)
        XCTAssertEqual(Set(fingerprints.values.map { Data($0) }).count, 12)
        for required in VideoBackdrop.allCases {
            XCTAssertNotNil(fingerprints[required], "Studio Stage preset missing: \(required.rawValue)")
        }
    }

    // MARK: - Custom image wallpaper

    private func writeTestPNG(
        to url: URL,
        width: Int,
        height: Int,
        draw: (CGContext, CGFloat, CGFloat) -> Void
    ) throws {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: VideoBackdropRenderer.colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw NSError(domain: "VideoBeautifyTests", code: 10)
        }
        draw(ctx, CGFloat(width), CGFloat(height))
        let image = try XCTUnwrap(ctx.makeImage())
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    private func pixelRGBA(in image: CGImage, x: Int, y: Int) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: 4)
        buffer.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1,
                                   bitsPerComponent: 8, bytesPerRow: 4,
                                   space: VideoBackdropRenderer.colorSpace,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y),
                                           width: image.width, height: image.height))
            }
        }
        return buffer
    }

    private func makeTriColorPNG(at url: URL) throws {
        try writeTestPNG(to: url, width: 300, height: 100) { ctx, w, h in
            ctx.setFillColor(CGColor(colorSpace: VideoBackdropRenderer.colorSpace,
                                     components: [0.9, 0.1, 0.1, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: w / 3, height: h))
            ctx.setFillColor(CGColor(colorSpace: VideoBackdropRenderer.colorSpace,
                                     components: [0.1, 0.75, 0.25, 1])!)
            ctx.fill(CGRect(x: w / 3, y: 0, width: w / 3, height: h))
            ctx.setFillColor(CGColor(colorSpace: VideoBackdropRenderer.colorSpace,
                                     components: [0.1, 0.2, 0.9, 1])!)
            ctx.fill(CGRect(x: 2 * w / 3, y: 0, width: w / 3, height: h))
        }
    }

    func testCustomBackdropImageAspectFillsCoverAndCenters() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("tricolor.png")
        try makeTriColorPNG(at: png)

        // Wide 3:1 image rendered as a square: cover uses the center third (green).
        let rendered = try VideoBackdropRenderer.renderCustomImage(at: png, blurRadius: 0,
                                                                   size: CGSize(width: 120, height: 120))
        XCTAssertEqual(rendered.width, 120)
        XCTAssertEqual(rendered.height, 120)
        for (x, y) in [(2, 2), (60, 60), (117, 117), (2, 117), (117, 2)] {
            let p = pixelRGBA(in: rendered, x: x, y: y)
            XCTAssertGreaterThan(p[1], 120, "aspect-fill should show centered green at (\(x),\(y))")
            XCTAssertLessThan(p[0], 90, "red side band must be cropped out at (\(x),\(y))")
            XCTAssertLessThan(p[2], 120, "blue side band must be cropped out at (\(x),\(y))")
        }
    }

    func testCustomBackdropBlurClampsExtentWithoutEdgeDarkening() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("quadrants.png")
        try writeTestPNG(to: png, width: 120, height: 120) { ctx, w, h in
            let cs = VideoBackdropRenderer.colorSpace
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.9, 0.15, 0.15, 1])!)
            ctx.fill(CGRect(x: 0, y: h / 2, width: w / 2, height: h / 2)) // top-left red
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.1, 0.8, 0.25, 1])!)
            ctx.fill(CGRect(x: w / 2, y: h / 2, width: w / 2, height: h / 2)) // top-right green
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.1, 0.25, 0.9, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h / 2)) // bottom-left blue
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.95, 0.8, 0.1, 1])!)
            ctx.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h / 2)) // bottom-right yellow
        }

        let sharp = try VideoBackdropRenderer.renderCustomImage(at: png, blurRadius: 0,
                                                                size: CGSize(width: 120, height: 120))
        let blurred = try VideoBackdropRenderer.renderCustomImage(at: png, blurRadius: 16,
                                                                  size: CGSize(width: 120, height: 120))
        XCTAssertEqual(blurred.width, 120)
        XCTAssertEqual(blurred.height, 120)
        // Edge-clamped blur must keep corners bright (no transparent-black bleed).
        for (x, y) in [(1, 1), (118, 1), (1, 118), (118, 118)] {
            let p = pixelRGBA(in: blurred, x: x, y: y)
            let sum = Int(p[0]) + Int(p[1]) + Int(p[2])
            XCTAssertGreaterThan(sum, 200, "blurred corner darkened at (\(x),\(y)): \(p)")
        }
        // Clamped range: extreme radii never crash and still render.
        XCTAssertNotNil(try? VideoBackdropRenderer.renderCustomImage(at: png, blurRadius: 400,
                                                                     size: CGSize(width: 64, height: 64)))
        XCTAssertEqual(VideoBackdropRenderer.clampedBlurRadius(-5), 0)
        XCTAssertEqual(VideoBackdropRenderer.clampedBlurRadius(99), 40)
        XCTAssertEqual(VideoBackdropRenderer.clampedBlurRadius(.nan), 0)
        XCTAssertNotEqual(Data(pixelFingerprint(of: sharp)), Data(pixelFingerprint(of: blurred)))
    }

    func testCustomBackdropImageFailClosedErrors() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = dir.appendingPathComponent("missing.png")
        XCTAssertThrowsError(try VideoBackdropRenderer.renderCustomImage(at: missing,
                                                                        size: CGSize(width: 64, height: 64))) { error in
            XCTAssertEqual(error as? VideoBeautifyError, .backdropImageNotFound(missing.path))
        }
        let bogus = dir.appendingPathComponent("not-an-image.png")
        try Data("not really a png".utf8).write(to: bogus)
        XCTAssertThrowsError(try VideoBackdropRenderer.renderCustomImage(at: bogus,
                                                                        size: CGSize(width: 64, height: 64))) { error in
            guard case .backdropImageUnreadable(let path)? = error as? VideoBeautifyError else {
                return XCTFail("Expected backdropImageUnreadable, got \(error)")
            }
            XCTAssertEqual(path, bogus.path)
        }
        // Options clamp blur into 0...40.
        XCTAssertEqual(VideoBeautifyOptions(backdropBlurRadius: -3).backdropBlurRadius, 0)
        XCTAssertEqual(VideoBeautifyOptions(backdropBlurRadius: 120).backdropBlurRadius, 40)
        let url = URL(fileURLWithPath: "/tmp/wallpaper.png")
        XCTAssertEqual(VideoBeautifyOptions(backdropImageURL: url, backdropBlurRadius: 12).backdropImageURL, url)
    }

    func testCleanStudioBackdropCompositesCenteredWindowWithShadow() throws {
        let source = makeSyntheticWindow(width: 320, height: 200)
        let plan = VideoBeautifyMath.plan(sourceSize: CGSize(width: source.width, height: source.height),
                                          aspect: .original, preset: .master)
        XCTAssertEqual(plan.outputSize, CGSize(width: 320, height: 200))
        XCTAssertEqual(plan.windowRect.midX, 160, accuracy: 0.01)
        XCTAssertEqual(plan.windowRect.midY, 100, accuracy: 0.01)
        XCTAssertGreaterThan(plan.cornerRadius, 0)
        XCTAssertGreaterThan(plan.shadowBlur, 0)
        XCTAssertLessThan(plan.shadowOffset.height, 0)
        XCTAssertGreaterThan(plan.padding, 0)
        XCTAssertGreaterThanOrEqual(plan.windowRect.minX, plan.padding - 0.001)
        XCTAssertGreaterThanOrEqual(plan.windowRect.minY, plan.padding - 0.001)

        let backdrop = try XCTUnwrap(VideoBackdropRenderer.render(preset: .clean, size: plan.outputSize))
        let composed = try XCTUnwrap(VideoFrameCompositor.compose(source: source, backdrop: backdrop, plan: plan))
        XCTAssertEqual(composed.width, Int(plan.outputSize.width))
        XCTAssertEqual(composed.height, Int(plan.outputSize.height))
    }

    func testCompositorDrawsBackdropAndWindowIntoOutputSize() throws {
        let source = makeSyntheticWindow()
        let plan = VideoBeautifyMath.plan(sourceSize: CGSize(width: source.width, height: source.height),
                                          aspect: .wide, preset: .social)
        let backdrop = try XCTUnwrap(VideoBackdropRenderer.render(preset: .midnight, size: plan.outputSize))
        let composed = try XCTUnwrap(VideoFrameCompositor.compose(source: source, backdrop: backdrop, plan: plan))
        XCTAssertEqual(composed.width, Int(plan.outputSize.width))
        XCTAssertEqual(composed.height, Int(plan.outputSize.height))
    }

    func testSharedExporterSourceIsIdenticalBetweenAppAndCLI() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let appFile = repoRoot.appendingPathComponent("XGlassShot/VideoBeautifyExporter.swift")
        let cliFile = repoRoot.appendingPathComponent("xglassshot-cli/Sources/Support/VideoBeautifyExporter.swift")
        let appData = try Data(contentsOf: appFile)
        let cliData = try Data(contentsOf: cliFile)
        XCTAssertEqual(appData, cliData, "Keep XGlassShot/VideoBeautifyExporter.swift and the CLI copy in sync.")
    }
}

final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []

    func add(_ value: Double) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    func snapshot() -> [Double] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

final class VideoBeautifyExporterIntegrationTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createSyntheticMOV(
        at url: URL,
        size: CGSize,
        frameCount: Int,
        fps: Int32
    ) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height)
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height)
            ]
        )
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        for i in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            let pixelBuffer = try makePixelBuffer(width: Int(size.width), height: Int(size.height), index: i)
            adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status == .failed, let error = writer.error { throw error }
    }

    private func makePixelBuffer(width: Int, height: Int, index: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer = buffer else {
            throw NSError(domain: "VideoBeautifyTests", code: 2)
        }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        if let base = CVPixelBufferGetBaseAddress(pixelBuffer),
           let ctx = CGContext(
            data: base, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
           ) {
            let hue = CGFloat(index % 10) / 10.0
            ctx.setFillColor(red: hue, green: 0.35, blue: 1.0 - hue, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: (index * 12) % max(1, width - 30), y: 24, width: 30, height: 30))
        }
        return pixelBuffer
    }

    private func videoSize(of url: URL) async throws -> CGSize {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let transformed = natural.applying(transform)
        return CGSize(width: abs(transformed.width), height: abs(transformed.height))
    }

    private func mp4IsFastStart(_ data: Data) -> Bool {
        guard let moov = data.range(of: Data("moov".utf8)),
              let mdat = data.range(of: Data("mdat".utf8)) else { return false }
        return moov.lowerBound < mdat.lowerBound
    }

    func testExportMasterMP4WithTrimBackdropAndAspect() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("source.mov")
        try await createSyntheticMOV(at: input, size: CGSize(width: 480, height: 300), frameCount: 45, fps: 30)

        let output = dir.appendingPathComponent("master.mp4")
        let progress = ProgressRecorder()
        let options = VideoBeautifyOptions(
            backdrop: .aurora,
            aspect: .wide,
            preset: .master,
            trimStart: 0.2,
            trimEnd: 1.1
        )
        let result = try await VideoBeautifyExporter.export(input: input, output: output, options: options) { value in
            progress.add(value)
        }

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(result.preset, .master)
        XCTAssertEqual(result.aspect, .wide)
        XCTAssertEqual(result.backdrop, .aurora)
        XCTAssertEqual(result.width, 1920)
        XCTAssertEqual(result.height, 1080)
        XCTAssertEqual(result.duration, 0.9, accuracy: 0.02)
        XCTAssertGreaterThan(result.byteSize, 10_000)
        XCTAssertLessThanOrEqual(result.byteSize, 3_000_000)

        let size = try await videoSize(of: output)
        XCTAssertEqual(size.width, 1920)
        XCTAssertEqual(size.height, 1080)

        let asset = AVURLAsset(url: output)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 0.9, accuracy: 0.2)

        let data = try Data(contentsOf: output)
        XCTAssertTrue(mp4IsFastStart(data), "MP4 should have moov atom before mdat (faststart).")
        XCTAssertNil(output.pathComponents.first { $0.hasPrefix(".lumicat-export-") })
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.contains(".sb-") || $0.hasPrefix(".lumicat-export-") }
        XCTAssertTrue(leftovers.isEmpty, "Export should not leave staging sidecars: \(leftovers)")

        let values = progress.snapshot()
        XCTAssertFalse(values.isEmpty)
        XCTAssertTrue(values.allSatisfy { $0 >= 0 && $0 <= 1 })
    }

    func testExportSocialMP4StaysUnderThreeMegabytes() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("source2.mov")
        try await createSyntheticMOV(at: input, size: CGSize(width: 1280, height: 720), frameCount: 60, fps: 30)

        let output = dir.appendingPathComponent("social.mp4")
        let options = VideoBeautifyOptions(backdrop: .midnight, aspect: .vertical, preset: .social)
        let result = try await VideoBeautifyExporter.export(input: input, output: output, options: options)

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(result.width, 720)
        XCTAssertEqual(result.height, 1280)
        XCTAssertLessThan(result.byteSize, 3_000_000, "Social export must stay comfortably under 3 MB.")
        let actualSize = try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber
        XCTAssertLessThan(actualSize?.int64Value ?? 0, 3_000_000)

        let size = try await videoSize(of: output)
        XCTAssertEqual(size.width, 720)
        XCTAssertEqual(size.height, 1280)
    }

    func testExportCrispGIFProducesValidGIFAndReplacesExistingOutput() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("source3.mov")
        try await createSyntheticMOV(at: input, size: CGSize(width: 640, height: 360), frameCount: 45, fps: 30)

        let output = dir.appendingPathComponent("crisp.gif")
        try Data("stale".utf8).write(to: output)
        let options = VideoBeautifyOptions(backdrop: .peach, aspect: .wide, preset: .gif, trimStart: 0.1, trimEnd: 1.1)
        let result = try await VideoBeautifyExporter.export(input: input, output: output, options: options)

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(result.width, 640)
        XCTAssertEqual(result.height, 360)
        XCTAssertGreaterThanOrEqual(result.frameCount, 10)
        XCTAssertLessThanOrEqual(result.frameCount, 20) // 15fps sampled over ~1s

        let data = try Data(contentsOf: output)
        XCTAssertTrue(String(decoding: data.prefix(4), as: UTF8.self) == "GIF8")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(output as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), result.frameCount)
        let fileProps = try XCTUnwrap(CGImageSourceCopyProperties(source, nil) as? [CFString: Any])
        let gifDict = fileProps[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        XCTAssertEqual(gifDict?[kCGImagePropertyGIFLoopCount] as? Int, 0, "Crisp GIFs should loop forever.")
        let first = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(first.width, 640)
        XCTAssertEqual(first.height, 360)
    }

    func testInvalidTrimAndMissingInputErrors() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = dir.appendingPathComponent("nope.mov")
        do {
            _ = try await VideoBeautifyExporter.export(input: missing, output: dir.appendingPathComponent("out.mp4"))
            XCTFail("Expected inputNotFound")
        } catch {
            XCTAssertEqual(error as? VideoBeautifyError, .inputNotFound)
        }

        let input = dir.appendingPathComponent("short.mov")
        try await createSyntheticMOV(at: input, size: CGSize(width: 320, height: 200), frameCount: 20, fps: 30)
        var options = VideoBeautifyOptions()
        options.trimStart = 0.5
        options.trimEnd = 0.2
        do {
            _ = try await VideoBeautifyExporter.export(input: input, output: dir.appendingPathComponent("out.mp4"), options: options)
            XCTFail("Expected invalidTrimRange")
        } catch {
            XCTAssertEqual(error as? VideoBeautifyError, .invalidTrimRange)
        }
    }

    func testExportWithCustomBackdropImageAndBlur() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("source-custom.mov")
        try await createSyntheticMOV(at: input, size: CGSize(width: 320, height: 200), frameCount: 20, fps: 30)

        // Build a warm coral wallpaper PNG.
        let wallpaper = dir.appendingPathComponent("wallpaper.png")
        if let ctx = CGContext(data: nil, width: 480, height: 270, bitsPerComponent: 8,
                               bytesPerRow: 0, space: VideoBackdropRenderer.colorSpace,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.setFillColor(CGColor(colorSpace: VideoBackdropRenderer.colorSpace,
                                     components: [0.95, 0.45, 0.35, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 480, height: 270))
            if let png = ctx.makeImage(),
               let dest = CGImageDestinationCreateWithURL(wallpaper as CFURL, "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, png, nil)
                CGImageDestinationFinalize(dest)
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: wallpaper.path))

        let output = dir.appendingPathComponent("custom.mp4")
        let options = VideoBeautifyOptions(
            backdrop: .sunset,
            aspect: .original,
            preset: .master,
            backdropImageURL: wallpaper,
            backdropBlurRadius: 16
        )
        let result = try await VideoBeautifyExporter.export(input: input, output: output, options: options)
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(result.width, 320)
        XCTAssertEqual(result.height, 200)
        XCTAssertGreaterThan(result.byteSize, 5_000)

        let asset = AVURLAsset(url: output)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, 320)
        XCTAssertEqual(size.height, 200)

        // Missing custom wallpaper fails closed before producing an output file.
        let missingOutput = dir.appendingPathComponent("missing.mp4")
        let missingOptions = VideoBeautifyOptions(
            backdrop: .sunset,
            backdropImageURL: dir.appendingPathComponent("nope.png")
        )
        do {
            _ = try await VideoBeautifyExporter.export(input: input, output: missingOutput, options: missingOptions)
            XCTFail("Expected backdropImageNotFound")
        } catch {
            guard case .backdropImageNotFound(let path)? = error as? VideoBeautifyError else {
                return XCTFail("Expected backdropImageNotFound, got \(error)")
            }
            XCTAssertEqual(path, dir.appendingPathComponent("nope.png").path)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingOutput.path))
    }
}

final class StudioRecordingPreferenceTests: XCTestCase {
    func testRecordingStudioPreferencesDefaultsAndPersistence() throws {
        let suiteName = "VideoBeautifyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(GlassCapPreferences.hidesCursorWhileRecording(in: defaults))
        XCTAssertFalse(GlassCapPreferences.recordsSystemAudio(in: defaults))
        XCTAssertEqual(GlassCapPreferences.recordingFrameRate(in: defaults), 60)

        GlassCapPreferences.setHidesCursorWhileRecording(true, in: defaults)
        GlassCapPreferences.setRecordsSystemAudio(true, in: defaults)
        GlassCapPreferences.setRecordingFrameRate(30, in: defaults)
        XCTAssertTrue(GlassCapPreferences.hidesCursorWhileRecording(in: defaults))
        XCTAssertTrue(GlassCapPreferences.recordsSystemAudio(in: defaults))
        XCTAssertEqual(GlassCapPreferences.recordingFrameRate(in: defaults), 30)

        // Unsupported frame rates normalize to 60.
        GlassCapPreferences.setRecordingFrameRate(144, in: defaults)
        XCTAssertEqual(GlassCapPreferences.recordingFrameRate(in: defaults), 60)
        XCTAssertEqual(GlassCapPreferences.normalizedRecordingFrameRate(15), 60)
    }

    func testCleanStudioBackdropPreferencesDefaultAndPersist() throws {
        let suiteName = "StudioBackdropTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertFalse(GlassCapPreferences.cleanStudioBackdropEnabled(in: defaults))
        XCTAssertEqual(GlassCapPreferences.studioBackdrop(in: defaults), .clean)
        XCTAssertEqual(GlassCapPreferences.studioBackdropPresets, VideoBackdrop.allCases)
        XCTAssertEqual(GlassCapPreferences.studioBackdropPresets.count, 12)

        GlassCapPreferences.setCleanStudioBackdropEnabled(true, in: defaults)
        GlassCapPreferences.setStudioBackdrop(.obsidian, in: defaults)
        XCTAssertTrue(GlassCapPreferences.cleanStudioBackdropEnabled(in: defaults))
        XCTAssertEqual(GlassCapPreferences.studioBackdrop(in: defaults), .obsidian)

        // Every curated preset (including the new 5 and legacy ocean/midnight/slate) persists.
        for preset in VideoBackdrop.allCases {
            GlassCapPreferences.setStudioBackdrop(preset, in: defaults)
            XCTAssertEqual(GlassCapPreferences.studioBackdrop(in: defaults), preset)
        }
        defaults.set("mesh_indigo", forKey: GlassCapPreferences.studioBackdropPresetKey)
        XCTAssertEqual(GlassCapPreferences.studioBackdrop(in: defaults), .meshIndigo)
        defaults.set("not-a-backdrop", forKey: GlassCapPreferences.studioBackdropPresetKey)
        XCTAssertEqual(GlassCapPreferences.studioBackdrop(in: defaults), .clean)

        // Custom wallpaper image path persists and trims cleanly.
        XCTAssertNil(GlassCapPreferences.studioBackdropImagePath(in: defaults))
        GlassCapPreferences.setStudioBackdropImagePath("  /tmp/wall.png  ", in: defaults)
        XCTAssertEqual(GlassCapPreferences.studioBackdropImagePath(in: defaults), "/tmp/wall.png")
        GlassCapPreferences.setStudioBackdropImagePath("   ", in: defaults)
        XCTAssertNil(GlassCapPreferences.studioBackdropImagePath(in: defaults))
    }
}
