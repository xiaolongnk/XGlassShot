import XCTest
import CoreGraphics
import ImageIO
@testable import xglassshot

final class CLIV22FlagAndBackdropParsingTests: XCTestCase {

    func testRecordProofCommandParsesSingleWindowStudioFlags() throws {
        let command = try RecordCommand.parse([
            "--app", "QuietFox",
            "--backdrop", "clean",
            "--no-cursor",
            "--fps", "60",
            "--duration", "3",
            "--out", "/tmp/proof-quietfox-window.mp4"
        ])
        XCTAssertEqual(command.app, "QuietFox")
        XCTAssertNil(command.windowId)
        XCTAssertEqual(command.backdrop, "clean")
        XCTAssertTrue(command.noCursor)
        XCTAssertEqual(command.fps, 60)
        XCTAssertEqual(command.duration, 3)
        XCTAssertEqual(command.output, "/tmp/proof-quietfox-window.mp4")
    }

    func testRecordParsesWindowIDObsidianAndAutoAspect() throws {
        let command = try RecordCommand.parse([
            "--window-id", "4242",
            "--backdrop", "obsidian",
            "--aspect", "auto",
            "--duration", "1.5",
            "--output", "/tmp/obsidian.mp4"
        ])
        XCTAssertEqual(command.windowId, 4242)
        XCTAssertNil(command.app)
        XCTAssertEqual(command.backdrop, "obsidian")
        XCTAssertEqual(command.aspect, "auto")
        XCTAssertEqual(command.duration, 1.5)
        XCTAssertEqual(command.output, "/tmp/obsidian.mp4")
    }

    func testRecordParsesPeachAuroraNoneAndPortraitAspect() throws {
        let peach = try RecordCommand.parse(["--app", "LumaBar", "--backdrop", "peach", "--aspect", "16:9"])
        XCTAssertEqual(peach.backdrop, "peach")
        XCTAssertEqual(peach.aspect, "16:9")

        let aurora = try RecordCommand.parse(["--app", "HappyDiary", "--backdrop", "aurora"])
        XCTAssertEqual(aurora.backdrop, "aurora")

        let none = try RecordCommand.parse(["--app", "QuietFox", "--backdrop", "none", "--no-cursor"])
        XCTAssertEqual(none.backdrop, "none")
        XCTAssertTrue(none.noCursor)

        let vertical = try RecordCommand.parse(["--window-id", "7", "--backdrop", "clean", "--aspect", "9:16"])
        XCTAssertEqual(vertical.windowId, 7)
        XCTAssertEqual(vertical.aspect, "9:16")
    }

    func testRecordParsesCustomBackdropImageAndBlur() throws {
        let command = try RecordCommand.parse([
            "--app", "QuietFox",
            "--backdrop-image", "/tmp/wallpaper.png",
            "--backdrop-blur", "16",
            "--no-cursor",
            "--duration", "2",
            "--out", "/tmp/custom-image.mp4"
        ])
        XCTAssertEqual(command.backdropImage, "/tmp/wallpaper.png")
        XCTAssertEqual(command.backdropBlur, 16)
        XCTAssertNil(command.backdrop)
        XCTAssertEqual(command.duration, 2)

        let defaults = try RecordCommand.parse(["--app", "QuietFox", "--backdrop", "sunset"])
        XCTAssertNil(defaults.backdropImage)
        XCTAssertEqual(defaults.backdropBlur, 0)
        XCTAssertEqual(defaults.backdrop, "sunset")

        let combined = try RecordCommand.parse([
            "--app", "QuietFox", "--backdrop", "mesh-indigo", "--backdrop-image", "~/wall.heic", "--backdrop-blur", "0"
        ])
        XCTAssertEqual(combined.backdrop, "mesh-indigo")
        XCTAssertEqual(combined.backdropImage, "~/wall.heic")
        XCTAssertEqual(combined.backdropBlur, 0)
    }

    func testRecordBackdropSelectionMapsStudioStageAndNone() {
        XCTAssertEqual(RecordBackdropSelection(cliValue: "clean"), .studio(.clean))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "AURORA"), .studio(.aurora))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "peach"), .studio(.peach))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "obsidian"), .studio(.obsidian))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "sunset"), .studio(.sunset))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "sage"), .studio(.sage))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "lavender"), .studio(.lavender))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "cream"), .studio(.cream))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "mesh-indigo"), .studio(.meshIndigo))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "mesh_indigo"), .studio(.meshIndigo))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "MESHINDIGO"), .studio(.meshIndigo))
        XCTAssertEqual(RecordBackdropSelection(cliValue: "nOne"), RecordBackdropSelection.none)
        XCTAssertNil(RecordBackdropSelection(cliValue: "neon"))

        XCTAssertEqual(RecordBackdropSelection(cliValue: "clean")?.studioBackdrop, .clean)
        XCTAssertNil(RecordBackdropSelection(cliValue: "none")?.studioBackdrop)

        XCTAssertEqual(VideoBackdrop(cliValue: "clean"), .clean)
        XCTAssertEqual(VideoBackdrop(cliValue: "obsidian"), .obsidian)
        XCTAssertEqual(VideoBackdrop(cliValue: "mesh-indigo"), .meshIndigo)
        XCTAssertEqual(VideoBackdrop(cliValue: "mesh_indigo"), .meshIndigo)
        XCTAssertEqual(VideoBackdrop(cliValue: "meshindigo"), .meshIndigo)
        XCTAssertEqual(VideoBackdrop.allCases.count, 12)
        XCTAssertEqual(VideoAspect(cliValue: "auto"), .original)
        XCTAssertEqual(VideoAspect(cliValue: "16:9"), .wide)
        XCTAssertEqual(VideoAspect(cliValue: "9:16"), .vertical)

        let names = RecordBackdropSelection.acceptedNames
        for preset in VideoBackdrop.allCases {
            XCTAssertTrue(names.contains(preset.rawValue), "acceptedNames missing \(preset.rawValue)")
        }
        XCTAssertTrue(names.contains("none"))
        XCTAssertEqual(RecordBackdropSelection.studioPresets.count, 12)
    }

    func testCustomBackdropImageResolverFailsClosed() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let missing = dir.appendingPathComponent("missing.png").path
        XCTAssertThrowsError(try RecordBackdropImageResolver.resolve(path: missing, blurRadius: 0)) { error in
            XCTAssertEqual(error as? RecordBackdropImageError, .notFound(missing))
        }

        let bogus = dir.appendingPathComponent("bogus.png")
        try Data("not an image".utf8).write(to: bogus)
        XCTAssertThrowsError(try RecordBackdropImageResolver.resolve(path: bogus.path, blurRadius: 0)) { error in
            XCTAssertEqual(error as? RecordBackdropImageError, .unreadable(bogus.path))
        }

        XCTAssertThrowsError(try RecordBackdropImageResolver.resolve(path: "", blurRadius: 0)) { error in
            XCTAssertEqual(error as? RecordBackdropImageError, .emptyPath)
        }
        XCTAssertThrowsError(try RecordBackdropImageResolver.resolve(path: missing, blurRadius: 41)) { error in
            XCTAssertEqual(error as? RecordBackdropImageError, .invalidBlur(41))
        }
        XCTAssertThrowsError(try RecordBackdropImageResolver.resolve(path: missing, blurRadius: -1)) { error in
            XCTAssertEqual(error as? RecordBackdropImageError, .invalidBlur(-1))
        }

        let png = dir.appendingPathComponent("valid.png")
        let ctx = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                            space: VideoBackdropRenderer.colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: VideoBackdropRenderer.colorSpace,
                                 components: [0.2, 0.6, 0.9, 1])!)
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        let dest = CGImageDestinationCreateWithURL(png as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))

        let resolved = try RecordBackdropImageResolver.resolve(path: png.path, blurRadius: 16)
        XCTAssertEqual(resolved.url, png)
        XCTAssertEqual(resolved.blurRadius, 16)
        XCTAssertEqual(RecordBackdropImage.blurRange, 0...40)
    }

    func testCapabilitiesAdvertiseV22SingleWindowStudioFlags() throws {
        let data = Data(CapabilitiesCommand.jsonString().utf8)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let commands = try XCTUnwrap(root["commands"] as? [[String: Any]])
        let record = try XCTUnwrap(commands.first { ($0["name"] as? String) == "record" })
        let options = Set(try XCTUnwrap(record["options"] as? [String]))
        for option in ["--app", "--window-id", "--backdrop", "--backdrop-image", "--backdrop-blur", "--aspect", "--no-cursor", "--duration", "--out"] {
            XCTAssertTrue(options.contains(option), "record missing \(option)")
        }
        let results = Set(try XCTUnwrap(record["result"] as? [String]))
        for field in ["backdrop", "aspect", "cursor", "fps", "backdrop_image", "backdrop_blur"] {
            XCTAssertTrue(results.contains(field), "record result missing \(field)")
        }
        let notes = (root["notes"] as? [String] ?? []).joined(separator: "\n")
        XCTAssertTrue(notes.contains("desktopIndependentWindow"))
        XCTAssertTrue(notes.contains("showsCursor=false"))
        XCTAssertTrue(notes.contains("--out"))
        // All 12 curated backdrops are listed in capabilities notes.
        for preset in VideoBackdrop.allCases {
            XCTAssertTrue(notes.contains(preset.rawValue), "capabilities notes missing backdrop \(preset.rawValue)")
        }
        XCTAssertTrue(notes.contains("--backdrop-image"))
        XCTAssertTrue(notes.contains("--backdrop-blur"))
    }
}

final class ScreenCaptureWindowSelectorTests: XCTestCase {
    private func candidate(
        id: Int,
        app: String,
        bundle: String = "",
        title: String = "",
        x: Int = 0, y: Int = 0, w: Int = 800, h: Int = 600,
        layer: Int = 0,
        order: Int = 0,
        pid: Int = 501,
        onScreen: Bool = true
    ) -> ScreenCaptureWindowCandidate {
        ScreenCaptureWindowCandidate(
            record: WindowRecord(window_id: id, app: app, title: title,
                                 x: x, y: y, width: w, height: h, pid: pid),
            bundleIdentifier: bundle,
            layer: layer,
            order: order,
            isOnScreen: onScreen
        )
    }

    func testAppSelectsPrimaryLargestVisibleWindow() {
        let candidates = [
            candidate(id: 10, app: "QuietFox", bundle: "com.quietfox.app", w: 720, h: 460, order: 0),
            candidate(id: 11, app: "QuietFox", bundle: "com.quietfox.app", w: 1280, h: 820, order: 1),
            candidate(id: 12, app: "QuietFox", bundle: "com.quietfox.app", title: "Inspector", w: 260, h: 180, order: 2),
            candidate(id: 13, app: "QuietFox", bundle: "com.quietfox.app", w: 3000, h: 2000, layer: 3, order: 3),
            candidate(id: 14, app: "LumaBar", bundle: "com.lumabar.app", w: 2400, h: 1400, order: 4),
            candidate(id: 15, app: "QuietFox", bundle: "com.quietfox.app", w: 1800, h: 1200, order: 5, onScreen: false)
        ]
        // Biggest eligible on-screen normal window wins (id 11), never the offscreen/panel/other-app ones.
        XCTAssertEqual(ScreenCaptureWindowSelector.match(app: "QuietFox", in: candidates)?.window_id, 11)
        XCTAssertEqual(ScreenCaptureWindowSelector.match(app: " quietfox ", in: candidates)?.window_id, 11)
    }

    func testBundleIdentifierSelectsTargetApp() {
        let candidates = [
            candidate(id: 20, app: "QuietFox", bundle: "com.quietfox.app", w: 900, h: 600, order: 0),
            candidate(id: 21, app: "LumaBar", bundle: "com.lumabar.app", w: 1400, h: 900, order: 1),
            candidate(id: 22, app: "LumaBar", bundle: "com.lumabar.app", w: 1200, h: 800, order: 2)
        ]
        XCTAssertEqual(ScreenCaptureWindowSelector.match(app: "com.lumabar.app", in: candidates)?.window_id, 21)
        XCTAssertEqual(ScreenCaptureWindowSelector.match(app: "com.quietfox.app", in: candidates)?.window_id, 20)
        XCTAssertNil(ScreenCaptureWindowSelector.match(app: "com.missing.app", in: candidates))
        XCTAssertNil(ScreenCaptureWindowSelector.match(app: "   ", in: candidates))
    }

    func testTieBreaksByFrontToBackOrderAndWindowIDNeedsEligibility() {
        let tied = [
            candidate(id: 31, app: "LumaBar", w: 1000, h: 700, order: 0),
            candidate(id: 32, app: "LumaBar", w: 1000, h: 700, order: 1),
            candidate(id: 33, app: "LumaBar", w: 1000, h: 700, order: 2)
        ]
        XCTAssertEqual(ScreenCaptureWindowSelector.match(app: "LumaBar", in: tied)?.window_id, 31)

        let mixed = [
            candidate(id: 40, app: "QuietFox", order: 0),
            candidate(id: 41, app: "Dock", layer: 20, order: 1),
            candidate(id: 42, app: "QuietFox", order: 2, onScreen: false)
        ]
        XCTAssertEqual(ScreenCaptureWindowSelector.match(windowID: 40, in: mixed)?.window_id, 40)
        XCTAssertNil(ScreenCaptureWindowSelector.match(windowID: 41, in: mixed))
        XCTAssertNil(ScreenCaptureWindowSelector.match(windowID: 42, in: mixed))
        XCTAssertNil(ScreenCaptureWindowSelector.match(windowID: 999, in: mixed))
    }
}

final class StudioStageBackdropCompositorTests: XCTestCase {

    private func makeSyntheticWindow(width: Int = 320, height: Int = 200) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: 0, space: VideoBackdropRenderer.colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(colorSpace: VideoBackdropRenderer.colorSpace,
                                 components: [0.12, 0.42, 0.88, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    private func fingerprint(of image: CGImage) -> [UInt8] {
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

    private func pixel(in image: CGImage, x: Int, y: Int) -> [UInt8] {
        var buffer = [UInt8](repeating: 0, count: 4)
        buffer.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(data: raw.baseAddress, width: 1, height: 1,
                                   bitsPerComponent: 8, bytesPerRow: 4,
                                   space: VideoBackdropRenderer.colorSpace,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
            }
        }
        return buffer
    }

    func testStudioStageBackdropsRenderDistinctlyIncludingCleanAndObsidian() throws {
        var prints: [VideoBackdrop: Data] = [:]
        for preset in VideoBackdrop.allCases {
            let image = try XCTUnwrap(VideoBackdropRenderer.render(preset: preset, size: CGSize(width: 320, height: 180)))
            XCTAssertEqual(image.width, 320)
            XCTAssertEqual(image.height, 180)
            let data = Data(fingerprint(of: image))
            XCTAssertTrue(data.contains { $0 != 0 })
            prints[preset] = data
        }
        XCTAssertEqual(prints.count, 12)
        XCTAssertEqual(Set(prints.values).count, 12)
    }

    func testAllTwelveStudioPresetsRenderNonBlankDistinctPixels() throws {
        // Non-downsampled pixel check: each preset produces a non-uniform, non-blank image.
        var fingerprints: Set<Data> = []
        for preset in VideoBackdrop.allCases {
            let image = try XCTUnwrap(VideoBackdropRenderer.render(preset: preset, size: CGSize(width: 96, height: 54)))
            var buffer = [UInt8](repeating: 0, count: 96 * 54 * 4)
            buffer.withUnsafeMutableBytes { raw in
                if let ctx = CGContext(data: raw.baseAddress, width: 96, height: 54,
                                       bitsPerComponent: 8, bytesPerRow: 96 * 4,
                                       space: VideoBackdropRenderer.colorSpace,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.draw(image, in: CGRect(x: 0, y: 0, width: 96, height: 54))
                }
            }
            let rgb = stride(from: 0, to: buffer.count, by: 4).map { buffer[$0] }
            XCTAssertGreaterThan(Set(rgb).count, 4, "\(preset.rawValue) looks blank/flat")
            XCTAssertTrue(rgb.contains { $0 > 0 }, "\(preset.rawValue) rendered black")
            // Gradient richness: at least 32 distinct RGB triples.
            var triples: Set<UInt32> = []
            for i in stride(from: 0, to: buffer.count, by: 4) {
                triples.insert(UInt32(buffer[i]) << 16 | UInt32(buffer[i + 1]) << 8 | UInt32(buffer[i + 2]))
            }
            XCTAssertGreaterThanOrEqual(triples.count, 32, "\(preset.rawValue) is not a smooth gradient")
            fingerprints.insert(Data(fingerprint(of: image)))
        }
        XCTAssertEqual(fingerprints.count, 12)
    }

    private func writeTestPNG(to url: URL, width: Int, height: Int, draw: (CGContext) -> Void) throws {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: VideoBackdropRenderer.colorSpace,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(ctx)
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    func testCustomImageBackdropAspectFillCenterAndBlur() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("tricolor.png")
        try writeTestPNG(to: png, width: 300, height: 100) { ctx in
            let cs = VideoBackdropRenderer.colorSpace
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.9, 0.1, 0.1, 1])!)
            ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.1, 0.75, 0.25, 1])!)
            ctx.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
            ctx.setFillColor(CGColor(colorSpace: cs, components: [0.1, 0.2, 0.9, 1])!)
            ctx.fill(CGRect(x: 200, y: 0, width: 100, height: 100))
        }

        // Square target from 3:1 image: cover crops to the centered green band.
        let rendered = try VideoBackdropRenderer.renderCustomImage(at: png, blurRadius: 0,
                                                                   size: CGSize(width: 120, height: 120))
        XCTAssertEqual(rendered.width, 120)
        XCTAssertEqual(rendered.height, 120)
        for (x, y) in [(2, 2), (60, 60), (117, 117)] {
            let p = pixel(in: rendered, x: x, y: y)
            XCTAssertGreaterThan(p[1], 120, "expected centered green at (\(x),\(y)): \(p)")
            XCTAssertLessThan(p[0], 90, "red band should be cropped at (\(x),\(y)): \(p)")
        }

        // Blur keeps corners bright (clamped to extent, no dark bleed).
        let blurred = try VideoBackdropRenderer.renderCustomImage(at: png, blurRadius: 16,
                                                                  size: CGSize(width: 120, height: 120))
        let corner = pixel(in: blurred, x: 1, y: 1)
        XCTAssertGreaterThan(Int(corner[0]) + Int(corner[1]) + Int(corner[2]), 120,
                             "blurred corner darkened: \(corner)")

        // Wide target (300x100) with blur shows all three bands softened at the seams.
        let wide = try VideoBackdropRenderer.renderCustomImage(at: png, blurRadius: 8,
                                                               size: CGSize(width: 300, height: 100))
        let left = pixel(in: wide, x: 5, y: 50)
        let right = pixel(in: wide, x: 295, y: 50)
        XCTAssertGreaterThan(left[0], left[2], "left band should stay red-warm: \(left)")
        XCTAssertGreaterThan(right[2], right[0], "right band should stay blue: \(right)")

        // Missing / unreadable file throws clear errors.
        let missing = dir.appendingPathComponent("missing.png")
        XCTAssertThrowsError(try VideoBackdropRenderer.renderCustomImage(at: missing,
                                                                        size: CGSize(width: 64, height: 64))) { error in
            XCTAssertEqual(error as? VideoBeautifyError, .backdropImageNotFound(missing.path))
        }
        let bogus = dir.appendingPathComponent("bogus.jpg")
        try Data("not an image".utf8).write(to: bogus)
        XCTAssertThrowsError(try VideoBackdropRenderer.renderCustomImage(at: bogus,
                                                                        size: CGSize(width: 64, height: 64))) { error in
            guard case .backdropImageUnreadable(let path)? = error as? VideoBeautifyError else {
                return XCTFail("Expected backdropImageUnreadable, got \(error)")
            }
            XCTAssertEqual(path, bogus.path)
        }
    }

    func testStudioStageLayoutMathForAutoWideAndPortraitAspects() {
        let source = CGSize(width: 1600, height: 1000)
        for aspect in [VideoAspect.original, .wide, .vertical] {
            let plan = VideoBeautifyMath.plan(sourceSize: source, aspect: aspect, preset: .master)
            let canvas = plan.outputSize
            // Centered window with balanced padding and preserved aspect.
            XCTAssertEqual(plan.windowRect.midX, canvas.width / 2, accuracy: 0.01)
            XCTAssertEqual(plan.windowRect.midY, canvas.height / 2, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(plan.windowRect.minX, plan.padding - 0.001)
            XCTAssertGreaterThanOrEqual(plan.windowRect.minY, plan.padding - 0.001)
            XCTAssertLessThanOrEqual(plan.windowRect.maxX, canvas.width - plan.padding + 0.001)
            XCTAssertLessThanOrEqual(plan.windowRect.maxY, canvas.height - plan.padding + 0.001)
            XCTAssertEqual(plan.windowRect.width / plan.windowRect.height,
                           source.width / source.height, accuracy: 0.002)
            // Rounded corners, soft Apple studio shadow and subtle rim.
            XCTAssertGreaterThan(plan.cornerRadius, 0)
            XCTAssertLessThanOrEqual(plan.cornerRadius, min(plan.windowRect.width, plan.windowRect.height) / 2)
            XCTAssertGreaterThan(plan.shadowBlur, 0)
            XCTAssertLessThan(plan.shadowOffset.height, 0)
            XCTAssertGreaterThan(plan.shadowOpacity, 0)
            XCTAssertGreaterThan(plan.hairlineWidth, 0)
        }
        let wide = VideoBeautifyMath.plan(sourceSize: source, aspect: .wide, preset: .master)
        XCTAssertEqual(wide.outputSize, CGSize(width: 1920, height: 1080))
        let portrait = VideoBeautifyMath.plan(sourceSize: source, aspect: .vertical, preset: .master)
        XCTAssertEqual(portrait.outputSize, CGSize(width: 1080, height: 1920))
        let auto = VideoBeautifyMath.plan(sourceSize: source, aspect: .original, preset: .master)
        XCTAssertEqual(auto.outputSize, source)
    }

    func testFrameCompositorPlacesWindowCenteredOverCleanBackdrop() throws {
        let source = makeSyntheticWindow(width: 320, height: 200)
        let plan = VideoBeautifyMath.plan(sourceSize: CGSize(width: source.width, height: source.height),
                                          aspect: .original, preset: .master)
        let clean = try XCTUnwrap(VideoBackdropRenderer.render(preset: .clean, size: plan.outputSize))
        let composed = try XCTUnwrap(VideoFrameCompositor.compose(source: source, backdrop: clean, plan: plan))
        XCTAssertEqual(composed.width, Int(plan.outputSize.width))
        XCTAssertEqual(composed.height, Int(plan.outputSize.height))

        // Center pixel is the captured window itself.
        let center = pixel(in: composed, x: composed.width / 2, y: composed.height / 2)
        XCTAssertGreaterThan(center[2], 180) // blue window
        XCTAssertGreaterThan(center[2], center[0] + 100)

        // Top-left canvas corner shows the clean light backdrop, not the blue window.
        let corner = pixel(in: composed, x: 1, y: 1)
        XCTAssertGreaterThan(corner[0], 160)
        XCTAssertGreaterThan(corner[1], 160)
        XCTAssertGreaterThan(corner[2], 160)
    }

    func testObsidianBackdropIsDarkStudioStage() throws {
        let image = try XCTUnwrap(VideoBackdropRenderer.render(preset: .obsidian, size: CGSize(width: 64, height: 36)))
        let center = pixel(in: image, x: 32, y: 18)
        XCTAssertLessThan(center[0], 70)
        XCTAssertLessThan(center[1], 70)
        XCTAssertLessThan(center[2], 90)
    }
}
