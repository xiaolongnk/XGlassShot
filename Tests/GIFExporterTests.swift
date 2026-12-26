import XCTest
import AVFoundation
import CoreGraphics
import ImageIO
@testable import CaptureCore

final class GIFExporterTests: XCTestCase {

    func testExportsValidGIF89aFromSyntheticMOVWithScalingAndLoopCount() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let movURL = dir.appendingPathComponent("sample.mov")
        try await createSyntheticMOV(at: movURL, size: CGSize(width: 1000, height: 600), frameCount: 10, fps: 10, distinctFrames: true)

        let gifURL = dir.appendingPathComponent("output.gif")
        var options = GIFExporter.Options()
        options.fps = .fps10
        options.maxWidth = .compact // 640px
        options.loopMode = .once
        options.deduplicateFrames = false

        let result = try await GIFExporter.export(from: movURL, to: gifURL, options: options)

        XCTAssertTrue(FileManager.default.fileExists(atPath: gifURL.path))
        let data = try Data(contentsOf: gifURL)
        XCTAssertEqual(String(decoding: data.prefix(6), as: UTF8.self), "GIF89a")
        XCTAssertGreaterThan(result.byteSize, 0)

        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gifURL as CFURL, nil))
        let count = CGImageSourceGetCount(source)
        XCTAssertGreaterThanOrEqual(count, 2)
        XCTAssertEqual(count, result.frameCount)

        let fileProps = try XCTUnwrap(CGImageSourceCopyProperties(source, nil) as? [CFString: Any])
        let gifDict = try XCTUnwrap(fileProps[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        let loopCount = gifDict[kCGImagePropertyGIFLoopCount] as? Int
        XCTAssertEqual(loopCount, 1)

        let firstImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertLessThanOrEqual(firstImage.width, 640)
        XCTAssertEqual(firstImage.width, 640)
        XCTAssertEqual(firstImage.height, 384)

        let frameProps = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let frameGIF = try XCTUnwrap(frameProps[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        let delay = (frameGIF[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (frameGIF[kCGImagePropertyGIFDelayTime] as? Double)
            ?? 0
        XCTAssertGreaterThan(delay, 0)
    }

    func testTrimRangeReducesFrameCount() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let movURL = dir.appendingPathComponent("trim.mov")
        try await createSyntheticMOV(at: movURL, size: CGSize(width: 320, height: 240), frameCount: 15, fps: 10, distinctFrames: true)

        var fullOptions = GIFExporter.Options()
        fullOptions.fps = .fps10
        fullOptions.deduplicateFrames = false
        let fullURL = dir.appendingPathComponent("full.gif")
        let fullResult = try await GIFExporter.export(from: movURL, to: fullURL, options: fullOptions)

        var trimOptions = fullOptions
        trimOptions.trimStart = 0.2
        trimOptions.trimEnd = 0.7
        let trimmedURL = dir.appendingPathComponent("trimmed.gif")
        let trimmedResult = try await GIFExporter.export(from: movURL, to: trimmedURL, options: trimOptions)

        XCTAssertLessThan(trimmedResult.frameCount, fullResult.frameCount)
        XCTAssertGreaterThanOrEqual(trimmedResult.frameCount, 2)
    }

    func testDuplicateFrameCoalescingMergesDelayAndShrinksByteSize() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let frameA = try makeSolidCGImage(width: 320, height: 200, red: 0.1, green: 0.3, blue: 0.8)
        let frameB = try makeSolidCGImage(width: 320, height: 200, red: 0.9, green: 0.2, blue: 0.3)

        var frames: [GIFExporter.InputFrame] = []
        for _ in 0..<6 {
            frames.append(GIFExporter.InputFrame(image: frameA, duration: 0.1))
        }
        for _ in 0..<4 {
            frames.append(GIFExporter.InputFrame(image: frameB, duration: 0.1))
        }

        var rawOptions = GIFExporter.Options()
        rawOptions.deduplicateFrames = false
        let rawURL = dir.appendingPathComponent("raw.gif")
        let rawResult = try await GIFExporter.export(frames: frames, to: rawURL, options: rawOptions)

        var dedupOptions = GIFExporter.Options()
        dedupOptions.deduplicateFrames = true
        let dedupURL = dir.appendingPathComponent("dedup.gif")
        let dedupResult = try await GIFExporter.export(frames: frames, to: dedupURL, options: dedupOptions)

        XCTAssertEqual(rawResult.frameCount, 10)
        XCTAssertEqual(dedupResult.frameCount, 2)
        XCTAssertEqual(dedupResult.deduplicatedCount, 8)
        XCTAssertLessThan(dedupResult.byteSize, rawResult.byteSize)

        let source = try XCTUnwrap(CGImageSourceCreateWithURL(dedupURL as CFURL, nil))
        let frame0Props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let frame0GIF = try XCTUnwrap(frame0Props[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        let delay0 = (frame0GIF[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? 0
        XCTAssertEqual(delay0, 0.6, accuracy: 0.02)
    }

    func testLiquidGlassFrameAddsPaddedCanvasDimensions() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let frameA = try makeSolidCGImage(width: 300, height: 200, red: 0.2, green: 0.6, blue: 0.9)
        let frameB = try makeSolidCGImage(width: 300, height: 200, red: 0.8, green: 0.4, blue: 0.2)

        var options = GIFExporter.Options()
        options.includeLiquidGlassFrame = true
        options.glassFramePadding = 24
        options.deduplicateFrames = false

        let gifURL = dir.appendingPathComponent("framed.gif")
        let result = try await GIFExporter.export(
            frames: [
                GIFExporter.InputFrame(image: frameA, duration: 0.1),
                GIFExporter.InputFrame(image: frameB, duration: 0.1)
            ],
            to: gifURL,
            options: options
        )

        XCTAssertEqual(Int(result.pixelSize.width), 300 + 48)
        XCTAssertEqual(Int(result.pixelSize.height), 200 + 48)
    }

    func testExclusiveWriteRefusesOverwriteAndHistoryDiscoversGIF() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let gifName = CaptureFileStore.filename(prefix: "clip", extension: "gif")
        let gifURL = dir.appendingPathComponent(gifName)
        try Data("existing".utf8).write(to: gifURL)

        let frameA = try makeSolidCGImage(width: 120, height: 80, red: 0.3, green: 0.5, blue: 0.7)
        do {
            _ = try await GIFExporter.export(
                frames: [GIFExporter.InputFrame(image: frameA, duration: 0.1)],
                to: gifURL
            )
            XCTFail("Expected overwrite to fail")
        } catch {
            // Expected CocoaError.fileWriteFileExists
        }

        let discovered = CaptureHistory.discover(in: dir)
        XCTAssertEqual(discovered.map { $0.url.resolvingSymlinksInPath() }, [gifURL.resolvingSymlinksInPath()])
        XCTAssertTrue(CaptureHistory.isGIF(gifURL))
        XCTAssertTrue(CaptureHistory.isImage(gifURL))
    }

    func testStreamingCoalescingCapsDelayAtTenSecondsAndGuardsInvalidDurations() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertEqual(GIFExporter.clampFrameDelay(.nan), 0.02, accuracy: 0.0001)
        XCTAssertEqual(GIFExporter.clampFrameDelay(.infinity), 0.02, accuracy: 0.0001)
        XCTAssertEqual(GIFExporter.clampFrameDelay(-1.5), 0.02, accuracy: 0.0001)
        XCTAssertEqual(GIFExporter.clampFrameDelay(0), 0.02, accuracy: 0.0001)
        XCTAssertEqual(GIFExporter.clampFrameDelay(25.0), 10.0, accuracy: 0.0001)

        let frameA = try makeSolidCGImage(width: 160, height: 120, red: 0.2, green: 0.4, blue: 0.8)
        let frames = (0..<150).map { _ in GIFExporter.InputFrame(image: frameA, duration: 0.1) }

        var options = GIFExporter.Options()
        options.deduplicateFrames = true
        let gifURL = dir.appendingPathComponent("capped.gif")
        let result = try await GIFExporter.export(frames: frames, to: gifURL, options: options)

        XCTAssertEqual(result.frameCount, 1)
        XCTAssertEqual(result.deduplicatedCount, 149)
        XCTAssertLessThanOrEqual(result.duration, 10.0)
        XCTAssertEqual(result.duration, 10.0, accuracy: 0.01)

        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gifURL as CFURL, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let gifDict = try XCTUnwrap(props[kCGImagePropertyGIFDictionary] as? [CFString: Any])
        let delay = (gifDict[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gifDict[kCGImagePropertyGIFDelayTime] as? Double)
            ?? 0
        XCTAssertLessThanOrEqual(delay, 10.0)
        XCTAssertGreaterThan(delay, 9.9)
    }

    // MARK: - Helpers

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSolidCGImage(width: Int, height: Int, red: CGFloat, green: CGFloat, blue: CGFloat) throws -> CGImage {
        guard let ctx = CGContext(
            data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "GIFExporterTests", code: 1)
        }
        ctx.setFillColor(red: red, green: green, blue: blue, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(ctx.makeImage())
    }

    private func createSyntheticMOV(
        at url: URL,
        size: CGSize,
        frameCount: Int,
        fps: Int32,
        distinctFrames: Bool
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
            let pixelBuffer = try makePixelBuffer(width: Int(size.width), height: Int(size.height), index: distinctFrames ? i : 0)
            let pts = CMTime(value: CMTimeValue(i), timescale: fps)
            adaptor.append(pixelBuffer, withPresentationTime: pts)
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status == .failed, let err = writer.error {
            throw err
        }
    }

    private func makePixelBuffer(width: Int, height: Int, index: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary,
            &buffer
        )
        guard status == kCVReturnSuccess, let pixelBuffer = buffer else {
            throw NSError(domain: "GIFExporterTests", code: 2)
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
            let hue = CGFloat(index % 12) / 12.0
            ctx.setFillColor(red: hue, green: 0.35, blue: 1.0 - hue, alpha: 1.0)
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            ctx.fill(CGRect(x: (index * 30) % max(1, width - 40), y: 40, width: 40, height: 40))
        }
        return pixelBuffer
    }
}
