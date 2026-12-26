import Foundation
import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@available(macOS 12.3, *)
enum GIFExportError: LocalizedError, Equatable {
    case unreadableVideo
    case noVideoTrack
    case invalidTrimRange
    case noFramesExtracted
    case destinationCreationFailed
    case destinationFinalizeFailed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unreadableVideo: return "Could not read the source video."
        case .noVideoTrack: return "The recording does not contain a video track."
        case .invalidTrimRange: return "The trim start time must be earlier than the end time."
        case .noFramesExtracted: return "No frames were available in the selected range."
        case .destinationCreationFailed: return "Could not create the GIF encoder."
        case .destinationFinalizeFailed: return "Could not finalize the GIF file."
        case .cancelled: return "GIF export was cancelled."
        }
    }
}

@available(macOS 12.3, *)
enum GIFExporter {
    enum FPS: Int, CaseIterable, Codable, Identifiable, Sendable {
        case fps10 = 10
        case fps15 = 15
        case fps20 = 20

        var id: Int { rawValue }
        var title: String { "\(rawValue) FPS" }
        var frameDuration: TimeInterval { 1.0 / Double(rawValue) }
    }

    enum MaxWidth: Int, CaseIterable, Codable, Identifiable, Sendable {
        case compact = 640
        case standard = 960
        case hd = 1280

        var id: Int { rawValue }
        var title: String { "\(rawValue)px" }
    }

    enum LoopMode: Int, CaseIterable, Codable, Identifiable, Sendable {
        case infinite = 0
        case once = 1

        var id: Int { rawValue }
    }

    struct Options: Codable, Equatable, Sendable {
        var fps: FPS = .fps15
        var maxWidth: MaxWidth = .standard
        var loopMode: LoopMode = .infinite
        var trimStart: TimeInterval?
        var trimEnd: TimeInterval?
        var includeLiquidGlassFrame: Bool = false
        var glassFramePadding: CGFloat = 28
        var glassFrameCornerRadius: CGFloat = 12
        var deduplicateFrames: Bool = true
        var deduplicationThreshold: Double = 0.002

        static let defaultsKeyPrefix = "gifExportPreset."

        static func loadFromDefaults(_ defaults: UserDefaults = .standard) -> Options {
            var options = Options()
            if let fpsRaw = defaults.object(forKey: defaultsKeyPrefix + "fps") as? Int,
               let fps = FPS(rawValue: fpsRaw) {
                options.fps = fps
            }
            if let widthRaw = defaults.object(forKey: defaultsKeyPrefix + "maxWidth") as? Int,
               let width = MaxWidth(rawValue: widthRaw) {
                options.maxWidth = width
            }
            if let loopRaw = defaults.object(forKey: defaultsKeyPrefix + "loopMode") as? Int,
               let loop = LoopMode(rawValue: loopRaw) {
                options.loopMode = loop
            }
            if defaults.object(forKey: defaultsKeyPrefix + "includeLiquidGlassFrame") != nil {
                options.includeLiquidGlassFrame = defaults.bool(forKey: defaultsKeyPrefix + "includeLiquidGlassFrame")
            }
            if defaults.object(forKey: defaultsKeyPrefix + "deduplicateFrames") != nil {
                options.deduplicateFrames = defaults.bool(forKey: defaultsKeyPrefix + "deduplicateFrames")
            }
            return options
        }

        func saveToDefaults(_ defaults: UserDefaults = .standard) {
            defaults.set(fps.rawValue, forKey: Self.defaultsKeyPrefix + "fps")
            defaults.set(maxWidth.rawValue, forKey: Self.defaultsKeyPrefix + "maxWidth")
            defaults.set(loopMode.rawValue, forKey: Self.defaultsKeyPrefix + "loopMode")
            defaults.set(includeLiquidGlassFrame, forKey: Self.defaultsKeyPrefix + "includeLiquidGlassFrame")
            defaults.set(deduplicateFrames, forKey: Self.defaultsKeyPrefix + "deduplicateFrames")
        }
    }

    struct InputFrame: @unchecked Sendable {
        let image: CGImage
        let duration: TimeInterval

        init(image: CGImage, duration: TimeInterval) {
            self.image = image
            self.duration = duration
        }
    }

    struct VideoMetadata: Sendable, Equatable {
        let duration: TimeInterval
        let naturalSize: CGSize
        let nominalFrameRate: Float
    }

    struct ExportResult: Sendable, Equatable {
        let url: URL
        let frameCount: Int
        let deduplicatedCount: Int
        let duration: TimeInterval
        let pixelSize: CGSize
        let byteSize: Int64
    }

    // MARK: - Inspection & Estimation

    static func inspectVideo(at url: URL) async throws -> VideoMetadata {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw GIFExportError.noVideoTrack }
        let durationTime = try await asset.load(.duration)
        let naturalSize = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let frameRate = try await track.load(.nominalFrameRate)
        let transformed = naturalSize.applying(transform)
        let size = CGSize(width: abs(transformed.width), height: abs(transformed.height))
        return VideoMetadata(
            duration: max(0, CMTimeGetSeconds(durationTime)),
            naturalSize: size,
            nominalFrameRate: frameRate
        )
    }

    static func estimateByteSize(duration: TimeInterval, naturalSize: CGSize, options: Options) -> Int64 {
        guard duration > 0, naturalSize.width > 0, naturalSize.height > 0 else { return 0 }
        let targetWidth = min(CGFloat(options.maxWidth.rawValue), naturalSize.width)
        let scale = targetWidth / naturalSize.width
        let targetHeight = max(1, naturalSize.height * scale)
        let pad = options.includeLiquidGlassFrame ? options.glassFramePadding * 2 : 0
        let pixelsPerFrame = Double(targetWidth + pad) * Double(targetHeight + pad)
        let frameCount = max(1.0, duration * Double(options.fps.rawValue))
        // Screen-recording GIFs compress well with LZW + frame deduplication (~0.18 bytes/pixel effective).
        let dedupFactor = options.deduplicateFrames ? 0.65 : 1.0
        let estimated = pixelsPerFrame * frameCount * 0.18 * dedupFactor
        return Int64(max(4096, estimated))
    }

    // MARK: - Export from MOV

    static func export(
        from sourceURL: URL,
        to destinationURL: URL,
        options: Options = Options(),
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportResult {
        try Task.checkCancellation()
        let frames = try await extractFrames(from: sourceURL, options: options) { extractProgress in
            progress?(extractProgress * 0.5)
        }
        return try await export(frames: frames, to: destinationURL, options: options) { encodeProgress in
            progress?(0.5 + encodeProgress * 0.5)
        }
    }

    // MARK: - Export from Frame Sequence

    static func export(
        frames: [InputFrame],
        to destinationURL: URL,
        options: Options = Options(),
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> ExportResult {
        try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            guard !frames.isEmpty else { throw GIFExportError.noFramesExtracted }

            let maxW = CGFloat(options.maxWidth.rawValue)
            var keptFrames: [(image: CGImage, delay: TimeInterval)] = []
            var deduplicatedCount = 0

            for (index, frame) in frames.enumerated() {
                try Task.checkCancellation()
                let scaled = scaleDownIfNeeded(frame.image, maxWidth: maxW) ?? frame.image
                let clampedDelay = max(0.02, frame.duration)

                if options.deduplicateFrames,
                   let last = keptFrames.last,
                   framesAreNearlyEqual(last.image, scaled, threshold: options.deduplicationThreshold) {
                    keptFrames[keptFrames.count - 1].delay += clampedDelay
                    deduplicatedCount += 1
                } else {
                    keptFrames.append((image: scaled, delay: clampedDelay))
                }
                progress?(0.35 * Double(index + 1) / Double(frames.count))
            }

            guard !keptFrames.isEmpty else { throw GIFExportError.noFramesExtracted }

            let stagedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("glasscap-gif-\(UUID().uuidString).gif")
            defer { try? FileManager.default.removeItem(at: stagedURL) }

            guard let destination = CGImageDestinationCreateWithURL(
                stagedURL as CFURL,
                UTType.gif.identifier as CFString,
                keptFrames.count,
                nil
            ) else {
                throw GIFExportError.destinationCreationFailed
            }

            let fileProperties: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFLoopCount: options.loopMode.rawValue
                ]
            ]
            CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)

            var compositorOptions = BeautifulExportCompositor.Options()
            compositorOptions.padding = options.glassFramePadding
            compositorOptions.cornerRadius = options.glassFrameCornerRadius
            compositorOptions.shadowRadius = 18
            compositorOptions.shadowOpacity = 0.30

            var finalPixelSize = CGSize(width: keptFrames[0].image.width, height: keptFrames[0].image.height)
            var totalDuration: TimeInterval = 0

            for (index, entry) in keptFrames.enumerated() {
                try Task.checkCancellation()
                let outputImage: CGImage
                if options.includeLiquidGlassFrame,
                   let framed = BeautifulExportCompositor.compose(cgImage: entry.image, options: compositorOptions) {
                    outputImage = framed
                } else {
                    outputImage = entry.image
                }
                if index == 0 {
                    finalPixelSize = CGSize(width: outputImage.width, height: outputImage.height)
                }
                totalDuration += entry.delay

                let frameProperties: [CFString: Any] = [
                    kCGImagePropertyGIFDictionary: [
                        kCGImagePropertyGIFUnclampedDelayTime: entry.delay,
                        kCGImagePropertyGIFDelayTime: entry.delay
                    ]
                ]
                CGImageDestinationAddImage(destination, outputImage, frameProperties as CFDictionary)
                progress?(0.35 + 0.60 * Double(index + 1) / Double(keptFrames.count))
            }

            guard CGImageDestinationFinalize(destination) else {
                throw GIFExportError.destinationFinalizeFailed
            }

            try Task.checkCancellation()
            // ImageIO may emit a "GIF87a" header for opaque frames even when GIF89a
            // delay/loop extensions are present; normalize to "GIF89a" for strict decoders.
            var gifData = try Data(contentsOf: stagedURL)
            if gifData.prefix(6) == Data("GIF87a".utf8) {
                gifData.replaceSubrange(0..<6, with: Data("GIF89a".utf8))
            }
            try CaptureFileStore.writeGIF(gifData, to: destinationURL)
            let byteSize = Int64(gifData.count)
            progress?(1.0)

            return ExportResult(
                url: destinationURL,
                frameCount: keptFrames.count,
                deduplicatedCount: deduplicatedCount,
                duration: totalDuration,
                pixelSize: finalPixelSize,
                byteSize: byteSize
            )
        }.value
    }

    // MARK: - Frame Extraction (AVAssetReader)

    private static func extractFrames(
        from sourceURL: URL,
        options: Options,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> [InputFrame] {
        let asset = AVURLAsset(url: sourceURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard let track = tracks.first else { throw GIFExportError.noVideoTrack }

        let totalDuration = max(0, CMTimeGetSeconds(try await asset.load(.duration)))
        let start = max(0, options.trimStart ?? 0)
        let end = min(totalDuration, options.trimEnd ?? totalDuration)
        guard end > start else { throw GIFExportError.invalidTrimRange }

        let transform = try await track.load(.preferredTransform)
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw GIFExportError.unreadableVideo
        }

        let startCM = CMTime(seconds: start, preferredTimescale: 600)
        let durationCM = CMTime(seconds: end - start, preferredTimescale: 600)
        reader.timeRange = CMTimeRange(start: startCM, duration: durationCM)

        let outputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let trackOutput = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        trackOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(trackOutput) else { throw GIFExportError.unreadableVideo }
        reader.add(trackOutput)

        guard reader.startReading() else { throw GIFExportError.unreadableVideo }

        let step = options.fps.frameDuration
        let maxW = CGFloat(options.maxWidth.rawValue)
        var nextSampleTime = start
        var frames: [InputFrame] = []
        let totalWindow = max(0.001, end - start)

        while reader.status == .reading {
            if Task.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            guard let sampleBuffer = trackOutput.copyNextSampleBuffer() else { break }
            let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            guard pts + 0.0001 >= nextSampleTime else { continue }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                  let cgImage = makeCGImage(from: pixelBuffer, transform: transform) else {
                continue
            }
            let scaled = scaleDownIfNeeded(cgImage, maxWidth: maxW) ?? cgImage
            frames.append(InputFrame(image: scaled, duration: step))
            nextSampleTime = max(nextSampleTime + step, pts + step * 0.5)
            progress?(min(1.0, max(0.0, (pts - start) / totalWindow)))
        }

        if reader.status == .failed {
            throw reader.error ?? GIFExportError.unreadableVideo
        }
        guard !frames.isEmpty else { throw GIFExportError.noFramesExtracted }
        return frames
    }

    // MARK: - CoreGraphics Helpers

    private static func makeCGImage(from pixelBuffer: CVPixelBuffer, transform: CGAffineTransform) -> CGImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let context = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ), let rawImage = context.makeImage() else {
            return nil
        }

        if transform.isIdentity { return rawImage }
        return applyTransform(transform, to: rawImage) ?? rawImage
    }

    private static func applyTransform(_ transform: CGAffineTransform, to image: CGImage) -> CGImage? {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let transformedRect = rect.applying(transform)
        let outW = Int(abs(transformedRect.width).rounded())
        let outH = Int(abs(transformedRect.height).rounded())
        guard outW > 0, outH > 0,
              let ctx = CGContext(
                data: nil, width: outW, height: outH,
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.translateBy(x: -transformedRect.origin.x, y: -transformedRect.origin.y)
        ctx.concatenate(transform)
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    private static func scaleDownIfNeeded(_ image: CGImage, maxWidth: CGFloat) -> CGImage? {
        let srcW = CGFloat(image.width)
        let srcH = CGFloat(image.height)
        guard srcW > maxWidth, srcW > 0, srcH > 0 else { return nil }
        let scale = maxWidth / srcW
        let dstW = max(1, Int((srcW * scale).rounded()))
        let dstH = max(1, Int((srcH * scale).rounded()))
        guard let ctx = CGContext(
            data: nil, width: dstW, height: dstH,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        return ctx.makeImage()
    }

    /// Compares two identically sized frames using a fast RGBA stride sample.
    static func framesAreNearlyEqual(_ lhs: CGImage, _ rhs: CGImage, threshold: Double = 0.002) -> Bool {
        guard lhs.width == rhs.width, lhs.height == rhs.height,
              lhs.width > 0, lhs.height > 0 else { return false }

        // Render both into compact 64x64 RGBA buffers for fast, format-agnostic comparison.
        let sampleSize = 64
        guard let lhsBytes = rgbaSampleBytes(for: lhs, size: sampleSize),
              let rhsBytes = rgbaSampleBytes(for: rhs, size: sampleSize) else {
            return false
        }

        var totalDiff: Int = 0
        let count = lhsBytes.count
        for i in 0..<count {
            totalDiff += abs(Int(lhsBytes[i]) - Int(rhsBytes[i]))
        }
        let normalizedDiff = Double(totalDiff) / (Double(count) * 255.0)
        return normalizedDiff <= threshold
    }

    private static func rgbaSampleBytes(for image: CGImage, size: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base, width: size, height: size,
                    bitsPerComponent: 8, bytesPerRow: size * 4,
                    space: colorSpace, bitmapInfo: bitmapInfo
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return ok ? bytes : nil
    }
}
