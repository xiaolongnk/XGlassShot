import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Shared models

nonisolated enum VideoBackdrop: String, CaseIterable, Codable, Sendable {
    case clean
    case aurora
    case peach
    case obsidian
    case ocean
    case midnight
    case slate
    case sunset
    case sage
    case lavender
    case cream
    case meshIndigo = "mesh-indigo"

    init?(cliValue: String) {
        let normalized = cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "mesh_indigo", "meshindigo", "mesh indigo":
            self = .meshIndigo
        default:
            guard let value = VideoBackdrop(rawValue: normalized) else { return nil }
            self = value
        }
    }

    var title: String {
        switch self {
        case .clean: return "Clean"
        case .aurora: return "Aurora"
        case .peach: return "Peach"
        case .obsidian: return "Obsidian"
        case .ocean: return "Ocean"
        case .midnight: return "Midnight"
        case .slate: return "Slate"
        case .sunset: return "Sunset"
        case .sage: return "Sage"
        case .lavender: return "Lavender"
        case .cream: return "Cream"
        case .meshIndigo: return "Mesh Indigo"
        }
    }

    /// Representative gradient stops (hex) used by compact studio swatches in the App UI.
    var swatchHexColors: [UInt32] {
        switch self {
        case .clean: return [0xFFFFFF, 0xF4F5F9, 0xE6E9F0]
        case .aurora: return [0xBFD4FF, 0xD9C8FF, 0xFFD9D2]
        case .peach: return [0xFFF6EC, 0xFFD8BE, 0xFFB39B]
        case .obsidian: return [0x050507, 0x0C0D12, 0x171A22]
        case .ocean: return [0x06173F, 0x0A3A86, 0x0E7490]
        case .midnight: return [0x05060B, 0x0C0E20, 0x151533]
        case .slate: return [0xF7F8FA, 0xEAEDF1, 0xD8DEE5]
        case .sunset: return [0xFFC46B, 0xFF7E79, 0x5E4BA8]
        case .sage: return [0xC9DBC3, 0xA5C7B4, 0xD6EBDF]
        case .lavender: return [0xF6F2FC, 0xD6C8F7, 0x8D93DB]
        case .cream: return [0xFFF8EC, 0xF0D7A8, 0xE2C08C]
        case .meshIndigo: return [0x0B0F35, 0x5B3CC4, 0x38BDF8]
        }
    }
}

nonisolated enum VideoAspect: String, CaseIterable, Codable, Sendable {
    case original = "original"
    case wide = "16:9"
    case vertical = "9:16"

    init?(cliValue: String) {
        let normalized = cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "original", "auto":
            self = .original
        case "16:9", "16x9", "wide", "landscape":
            self = .wide
        case "9:16", "9x16", "vertical", "portrait":
            self = .vertical
        default:
            return nil
        }
    }

    var title: String {
        switch self {
        case .original: return "Original"
        case .wide: return "16:9"
        case .vertical: return "9:16"
        }
    }

    var cliValue: String { rawValue }
}

nonisolated enum VideoExportPreset: String, CaseIterable, Codable, Sendable {
    case master
    case social
    case gif

    init?(cliValue: String) {
        self.init(rawValue: cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    var title: String {
        switch self {
        case .master: return "Master"
        case .social: return "Social"
        case .gif: return "GIF"
        }
    }

    var preferredExtension: String {
        switch self {
        case .gif: return "gif"
        default: return "mp4"
        }
    }

    var isVideoContainer: Bool { self != .gif }
}

// MARK: - Geometry & bitrate math (pure, unit-testable)

nonisolated struct VideoBeautifyPlan: Equatable, Sendable {
    let outputSize: CGSize
    let windowRect: CGRect
    let cornerRadius: CGFloat
    let shadowOffset: CGSize
    let shadowBlur: CGFloat
    let shadowOpacity: CGFloat
    let hairlineWidth: CGFloat
    let padding: CGFloat
}

nonisolated enum VideoBeautifyMath {
    // Social (< 3 MB) budget: keep a safe margin below 3,000,000 bytes for
    // container overhead and VBR overshoot so files always fit phone sharing.
    static let socialByteBudget = 2_900_000
    static let socialOverheadFactor = 0.90
    static let socialAudioBitrate = 96_000
    static let masterAudioBitrate = 160_000
    static let socialMinimumVideoBitrate = 64_000
    static let socialMaximumVideoBitrate = 12_000_000
    static let gifFrameRate = 15.0

    static let candidateFPSValues = [15, 24, 30, 60]

    /// Parses/clamps a requested capture frame rate to a supported range.
    static func normalizedFPS(_ raw: Int) -> Int {
        min(max(raw, 15), 60)
    }

    /// Source sampling rate for GIF exports.
    static func gifSampleTimes(start: TimeInterval, end: TimeInterval, fps: Double = gifFrameRate) -> [TimeInterval] {
        guard end > start, fps > 0 else { return [] }
        let step = 1.0 / fps
        var times: [TimeInterval] = []
        var t = start
        let epsilon = step * 0.25
        while t < end - epsilon && times.count < 1800 {
            times.append(t)
            t += step
        }
        if times.isEmpty { times.append(start) }
        return times
    }

    /// Clamps and validates an optional trim range against the media duration.
    static func resolveTrimRange(
        duration: TimeInterval,
        trimStart: TimeInterval?,
        trimEnd: TimeInterval?
    ) throws -> ClosedRange<TimeInterval> {
        guard duration.isFinite, duration > 0.01 else { throw VideoBeautifyError.noVideoTrack }
        let rawStart = (trimStart?.isFinite == true) ? trimStart! : 0
        let rawEnd = (trimEnd?.isFinite == true) ? trimEnd! : duration
        let start = min(max(rawStart, 0), duration)
        let end = min(max(rawEnd, 0), duration)
        guard end > start + 0.01 else { throw VideoBeautifyError.invalidTrimRange }
        return start...end
    }

    /// Computes a video bitrate so the encoded file stays under the social byte budget.
    static func socialTargetBitrate(
        duration: TimeInterval,
        hasAudio: Bool,
        audioBitrate: Int = socialAudioBitrate,
        byteBudget: Int = socialByteBudget
    ) -> Int {
        let seconds = max(duration, 0.1)
        let totalBits = Double(max(byteBudget, 250_000)) * 8.0 * socialOverheadFactor
        let audioBits = hasAudio ? Double(max(audioBitrate, 0)) * seconds : 0
        let videoBitsPerSecond = (totalBits - audioBits) / seconds
        let clamped = min(max(videoBitsPerSecond, Double(socialMinimumVideoBitrate)),
                          Double(socialMaximumVideoBitrate))
        return Int(clamped.rounded())
    }

    /// Estimated upper bound of the social file size for a computed bitrate.
    static func estimatedSocialByteSize(
        duration: TimeInterval,
        hasAudio: Bool,
        audioBitrate: Int = socialAudioBitrate
    ) -> Int {
        let bitrate = socialTargetBitrate(duration: duration, hasAudio: hasAudio, audioBitrate: audioBitrate)
        let audioBits = hasAudio ? Double(audioBitrate) * duration : 0
        return Int((Double(bitrate) * duration + audioBits) / 8.0)
    }

    /// High quality H.264 bitrate for the master preset.
    static func masterBitrate(outputSize: CGSize, frameRate: Double) -> Int {
        let fps = max(15.0, min(frameRate.isFinite ? frameRate : 30.0, 60.0))
        let fpsFactor = max(0.75, min(fps / 30.0, 1.5))
        let pixels = Double(max(outputSize.width, 2) * max(outputSize.height, 2))
        let bps = pixels * 5.0 * fpsFactor
        return Int(min(max(bps, 3_000_000), 40_000_000).rounded())
    }

    private static func evenDimension(_ value: CGFloat) -> CGFloat {
        let rounded = max(2, value.rounded())
        let asInt = Int(rounded)
        return CGFloat(asInt % 2 == 0 ? asInt : asInt + 1)
    }

    private static func sanitizedSourceSize(_ size: CGSize) -> CGSize {
        let w = size.width.isFinite && size.width >= 2 ? size.width : 1920
        let h = size.height.isFinite && size.height >= 2 ? size.height : 1080
        return CGSize(width: evenDimension(w), height: evenDimension(h))
    }

    private static func scaledToMaxLongEdge(_ source: CGSize, maxLongEdge: CGFloat) -> CGSize {
        let longEdge = max(source.width, source.height)
        let scale = longEdge > maxLongEdge ? maxLongEdge / longEdge : 1.0
        return CGSize(width: evenDimension(source.width * scale),
                      height: evenDimension(source.height * scale))
    }

    /// Target canvas dimensions for the aspect/preset combination.
    static func canvasSize(aspect: VideoAspect, preset: VideoExportPreset, sourceSize: CGSize) -> CGSize {
        let source = sanitizedSourceSize(sourceSize)
        switch aspect {
        case .wide:
            switch preset {
            case .master: return CGSize(width: 1920, height: 1080)
            case .social: return CGSize(width: 1280, height: 720)
            case .gif: return CGSize(width: 640, height: 360)
            }
        case .vertical:
            switch preset {
            case .master: return CGSize(width: 1080, height: 1920)
            case .social: return CGSize(width: 720, height: 1280)
            case .gif: return CGSize(width: 360, height: 640)
            }
        case .original:
            switch preset {
            case .master: return source
            case .social: return scaledToMaxLongEdge(source, maxLongEdge: 1280)
            case .gif: return scaledToMaxLongEdge(source, maxLongEdge: 640)
            }
        }
    }

    /// Balanced studio framing: centered window with aspect-fit, padding, rounded
    /// corners, soft shadow and hairline specular rim.
    static func plan(sourceSize: CGSize, aspect: VideoAspect, preset: VideoExportPreset) -> VideoBeautifyPlan {
        let source = sanitizedSourceSize(sourceSize)
        let canvas = canvasSize(aspect: aspect, preset: preset, sourceSize: source)
        let canvasMin = min(canvas.width, canvas.height)
        let padding = max(8, (canvasMin * 0.06).rounded())
        let availableWidth = max(2, canvas.width - padding * 2)
        let availableHeight = max(2, canvas.height - padding * 2)
        let scale = min(availableWidth / source.width, availableHeight / source.height)
        let windowWidth = max(2, source.width * scale)
        let windowHeight = max(2, source.height * scale)
        let windowRect = CGRect(
            x: (canvas.width - windowWidth) / 2,
            y: (canvas.height - windowHeight) / 2,
            width: windowWidth,
            height: windowHeight
        )
        let windowMin = min(windowWidth, windowHeight)
        let cornerRadius = max(6, min(windowMin * 0.032, canvasMin * 0.045))
        let shadowOffset = CGSize(width: 0, height: -max(2, canvasMin * 0.012))
        let shadowBlur = max(10, canvasMin * 0.028)
        let hairlineWidth = max(1, canvasMin / 900.0)
        return VideoBeautifyPlan(
            outputSize: canvas,
            windowRect: windowRect,
            cornerRadius: cornerRadius,
            shadowOffset: shadowOffset,
            shadowBlur: shadowBlur,
            shadowOpacity: 0.34,
            hairlineWidth: hairlineWidth,
            padding: padding
        )
    }
}

// MARK: - Options & errors

nonisolated struct VideoBeautifyOptions: Sendable, Equatable {
    var backdrop: VideoBackdrop = .aurora
    var aspect: VideoAspect = .original
    var preset: VideoExportPreset = .master
    var trimStart: TimeInterval?
    var trimEnd: TimeInterval?
    var includeShadow: Bool = true
    /// Optional custom wallpaper image; when set it overrides the preset gradient.
    var backdropImageURL: URL?
    /// Gaussian blur radius for the custom wallpaper, clamped to `0...40`.
    var backdropBlurRadius: Double = 0

    init(
        backdrop: VideoBackdrop = .aurora,
        aspect: VideoAspect = .original,
        preset: VideoExportPreset = .master,
        trimStart: TimeInterval? = nil,
        trimEnd: TimeInterval? = nil,
        includeShadow: Bool = true,
        backdropImageURL: URL? = nil,
        backdropBlurRadius: Double = 0
    ) {
        self.backdrop = backdrop
        self.aspect = aspect
        self.preset = preset
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.includeShadow = includeShadow
        self.backdropImageURL = backdropImageURL
        self.backdropBlurRadius = VideoBackdropRenderer.clampedBlurRadius(backdropBlurRadius)
    }
}

nonisolated struct VideoBeautifyResult: Sendable, Equatable {
    let url: URL
    let width: Int
    let height: Int
    let duration: TimeInterval
    let frameCount: Int
    let byteSize: Int64
    let preset: VideoExportPreset
    let aspect: VideoAspect
    let backdrop: VideoBackdrop
}

nonisolated enum VideoBeautifyError: LocalizedError, Equatable {
    case inputNotFound
    case unreadableVideo
    case noVideoTrack
    case invalidTrimRange
    case noFramesExtracted
    case rendererUnavailable
    case backdropImageNotFound(String)
    case backdropImageUnreadable(String)
    case writerFailed(String)

    var errorDescription: String? {
        switch self {
        case .inputNotFound: return "The input video file does not exist."
        case .unreadableVideo: return "Could not read the source video."
        case .noVideoTrack: return "The recording does not contain a video track."
        case .invalidTrimRange: return "The trim start time must be earlier than the end time."
        case .noFramesExtracted: return "No video frames were available in the requested range."
        case .rendererUnavailable: return "Could not create the video compositor."
        case .backdropImageNotFound(let path):
            return "Backdrop image not found: \(path). Provide a readable PNG, JPEG, HEIC, or WebP image."
        case .backdropImageUnreadable(let path):
            return "Could not read backdrop image: \(path). Provide a readable PNG, JPEG, HEIC, or WebP image."
        case .writerFailed(let message): return "Video export failed: \(message)"
        }
    }
}

// MARK: - Backdrop rendering (curated studio presets)

nonisolated enum VideoBackdropRenderer {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    private struct RGB {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat

        init(_ hex: UInt32) {
            r = CGFloat((hex >> 16) & 0xFF) / 255.0
            g = CGFloat((hex >> 8) & 0xFF) / 255.0
            b = CGFloat(hex & 0xFF) / 255.0
        }
    }

    private struct Orb {
        let center: CGPoint
        let radius: CGFloat
        let color: RGB
        let alpha: CGFloat
        let screen: Bool
    }

    private struct Palette {
        let base: [RGB]
        let baseLocations: [CGFloat]
        let orbs: [Orb]
        let vignetteAlpha: CGFloat
    }

    private static func color(_ rgb: RGB, alpha: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: colorSpace, components: [rgb.r, rgb.g, rgb.b, alpha])!
    }

    static let backdropBlurRange: ClosedRange<Double> = 0...40

    /// Clamps a custom-wallpaper blur radius into the supported `0...40` range.
    static func clampedBlurRadius(_ radius: Double) -> Double {
        guard radius.isFinite else { return 0 }
        return min(max(radius, backdropBlurRange.lowerBound), backdropBlurRange.upperBound)
    }

    /// Renders a custom wallpaper image as the studio backdrop: aspect-fill (cover)
    /// centered to `size`, optional edge-clamped Gaussian blur, opaque output.
    static func renderCustomImage(at url: URL, blurRadius: Double = 0, size: CGSize) throws -> CGImage {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            throw VideoBeautifyError.backdropImageNotFound(url.path)
        }
        guard fileManager.isReadableFile(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw VideoBeautifyError.backdropImageUnreadable(url.path)
        }
        guard let ciSource = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            throw VideoBeautifyError.backdropImageUnreadable(url.path)
        }
        let target = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        let srcExtent = ciSource.extent
        guard srcExtent.width > 0, srcExtent.height > 0 else {
            throw VideoBeautifyError.backdropImageUnreadable(url.path)
        }

        // Aspect-fill (cover): scale uniformly until both dimensions cover the
        // canvas, then center-crop the overflow so nothing stretches.
        let scale = max(target.width / srcExtent.width, target.height / srcExtent.height)
        let scaled = ciSource.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let cropRect = CGRect(
            x: scaled.extent.midX - target.width / 2,
            y: scaled.extent.midY - target.height / 2,
            width: target.width,
            height: target.height
        )
        var output = scaled.cropped(to: cropRect)
            .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))

        let radius = clampedBlurRadius(blurRadius)
        if radius > 0 {
            // Clamp to extent before blurring so edges replicate edge pixels
            // instead of sampling transparent black (no dark bleed/vignette).
            output = output.clampedToExtent()
                .applyingGaussianBlur(sigma: radius)
                .cropped(to: target)
        }

        let context = CIContext(options: [
            .workingColorSpace: colorSpace,
            .outputColorSpace: colorSpace,
            .useSoftwareRenderer: false
        ])
        guard let rendered = context.createCGImage(output, from: target, format: .RGBA8, colorSpace: colorSpace) else {
            throw VideoBeautifyError.backdropImageUnreadable(url.path)
        }

        // Flatten onto an opaque canvas so transparent wallpaper pixels never
        // leak through as alpha when composited into BGRA video frames.
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw VideoBeautifyError.rendererUnavailable
        }
        ctx.interpolationQuality = .high
        ctx.setFillColor(color(RGB(0x000000), alpha: 1.0))
        ctx.fill(target)
        ctx.draw(rendered, in: target)
        guard let flattened = ctx.makeImage() else {
            throw VideoBeautifyError.rendererUnavailable
        }
        return flattened
    }

    static func render(preset: VideoBackdrop, size: CGSize) -> CGImage? {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        let w = CGFloat(width)
        let h = CGFloat(height)
        let palette = palette(for: preset)

        let gradientColors = palette.base.map { color($0, alpha: 1.0) } as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradientColors,
                                     locations: palette.baseLocations) {
            ctx.drawLinearGradient(gradient,
                                   start: CGPoint(x: 0, y: h),
                                   end: CGPoint(x: w, y: 0),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        let minDim = min(w, h)
        for orb in palette.orbs {
            let center = CGPoint(x: orb.center.x * w, y: orb.center.y * h)
            let radius = orb.radius * minDim
            ctx.saveGState()
            if orb.screen { ctx.setBlendMode(.screen) }
            let colors = [color(orb.color, alpha: orb.alpha),
                          color(orb.color, alpha: orb.alpha * 0.35),
                          color(orb.color, alpha: 0.0)] as CFArray
            if let radial = CGGradient(colorsSpace: colorSpace, colors: colors,
                                       locations: [0.0, 0.55, 1.0]) {
                ctx.drawRadialGradient(radial,
                                       startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: radius,
                                       options: [])
            }
            ctx.restoreGState()
        }

        if palette.vignetteAlpha > 0 {
            let colors = [color(RGB(0x000000), alpha: 0.0),
                          color(RGB(0x000000), alpha: palette.vignetteAlpha)] as CFArray
            if let radial = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.55, 1.0]) {
                let center = CGPoint(x: w / 2, y: h / 2)
                ctx.drawRadialGradient(radial, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: max(w, h) * 0.72,
                                       options: [.drawsAfterEndLocation])
            }
        }

        return ctx.makeImage()
    }

    private static func palette(for preset: VideoBackdrop) -> Palette {
        switch preset {
        case .clean:
            // Minimal crisp studio pearl — clean product-demo stage.
            return Palette(
                base: [RGB(0xFFFFFF), RGB(0xF4F5F9), RGB(0xE6E9F0)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.50, y: 0.86), radius: 0.86, color: RGB(0xFFFFFF), alpha: 0.95, screen: false),
                    Orb(center: CGPoint(x: 0.12, y: 0.16), radius: 0.70, color: RGB(0xD8E2F2), alpha: 0.55, screen: false),
                    Orb(center: CGPoint(x: 0.88, y: 0.24), radius: 0.65, color: RGB(0xECE6FF), alpha: 0.45, screen: false),
                    Orb(center: CGPoint(x: 0.75, y: 0.95), radius: 0.50, color: RGB(0xF9F2EA), alpha: 0.50, screen: false)
                ],
                vignetteAlpha: 0.05)
        case .peach:
            return Palette(
                base: [RGB(0xFFF6EC), RGB(0xFFD8BE), RGB(0xFFB39B)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.18, y: 0.80), radius: 0.72, color: RGB(0xFFE9A8), alpha: 0.85, screen: false),
                    Orb(center: CGPoint(x: 0.88, y: 0.18), radius: 0.78, color: RGB(0xFF8F7A), alpha: 0.60, screen: false),
                    Orb(center: CGPoint(x: 0.55, y: 0.95), radius: 0.52, color: RGB(0xFFFBF4), alpha: 0.70, screen: false),
                    Orb(center: CGPoint(x: 0.05, y: 0.10), radius: 0.50, color: RGB(0xFFC7A8), alpha: 0.55, screen: false)
                ],
                vignetteAlpha: 0.05)
        case .aurora:
            return Palette(
                base: [RGB(0xBFD4FF), RGB(0xD9C8FF), RGB(0xFFD9D2)],
                baseLocations: [0.0, 0.52, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.16, y: 0.74), radius: 0.74, color: RGB(0x8EDBFF), alpha: 0.80, screen: false),
                    Orb(center: CGPoint(x: 0.82, y: 0.80), radius: 0.70, color: RGB(0xC7B4FF), alpha: 0.78, screen: false),
                    Orb(center: CGPoint(x: 0.84, y: 0.14), radius: 0.72, color: RGB(0xFFBFAE), alpha: 0.72, screen: false),
                    Orb(center: CGPoint(x: 0.22, y: 0.20), radius: 0.62, color: RGB(0xB6F3E4), alpha: 0.62, screen: false),
                    Orb(center: CGPoint(x: 0.50, y: 0.50), radius: 0.55, color: RGB(0xF2D4FF), alpha: 0.45, screen: false)
                ],
                vignetteAlpha: 0.04)
        case .ocean:
            return Palette(
                base: [RGB(0x06173F), RGB(0x0A3A86), RGB(0x0E7490)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.22, y: 0.78), radius: 0.78, color: RGB(0x2E6BFF), alpha: 0.72, screen: true),
                    Orb(center: CGPoint(x: 0.82, y: 0.26), radius: 0.80, color: RGB(0x22D3C5), alpha: 0.62, screen: true),
                    Orb(center: CGPoint(x: 0.62, y: 0.92), radius: 0.52, color: RGB(0x7DD3FC), alpha: 0.45, screen: true),
                    Orb(center: CGPoint(x: 0.08, y: 0.14), radius: 0.55, color: RGB(0x14B8A6), alpha: 0.40, screen: true)
                ],
                vignetteAlpha: 0.30)
        case .obsidian:
            // Deep neutral obsidian with cold steel rim light.
            return Palette(
                base: [RGB(0x050507), RGB(0x0C0D12), RGB(0x171A22)],
                baseLocations: [0.0, 0.50, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.20, y: 0.80), radius: 0.74, color: RGB(0x4B5563), alpha: 0.55, screen: true),
                    Orb(center: CGPoint(x: 0.84, y: 0.22), radius: 0.78, color: RGB(0x1E3A5F), alpha: 0.45, screen: true),
                    Orb(center: CGPoint(x: 0.58, y: 0.94), radius: 0.52, color: RGB(0x64748B), alpha: 0.30, screen: true),
                    Orb(center: CGPoint(x: 0.10, y: 0.08), radius: 0.48, color: RGB(0x0F172A), alpha: 0.40, screen: true)
                ],
                vignetteAlpha: 0.42)
        case .midnight:
            return Palette(
                base: [RGB(0x05060B), RGB(0x0C0E20), RGB(0x151533)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.24, y: 0.76), radius: 0.74, color: RGB(0x4F46E5), alpha: 0.62, screen: true),
                    Orb(center: CGPoint(x: 0.82, y: 0.30), radius: 0.76, color: RGB(0x8B5CF6), alpha: 0.45, screen: true),
                    Orb(center: CGPoint(x: 0.55, y: 0.06), radius: 0.58, color: RGB(0x2563EB), alpha: 0.38, screen: true),
                    Orb(center: CGPoint(x: 0.92, y: 0.92), radius: 0.44, color: RGB(0x818CF8), alpha: 0.30, screen: true)
                ],
                vignetteAlpha: 0.35)
        case .slate:
            return Palette(
                base: [RGB(0xF7F8FA), RGB(0xEAEDF1), RGB(0xD8DEE5)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.26, y: 0.82), radius: 0.78, color: RGB(0xFFFFFF), alpha: 0.85, screen: false),
                    Orb(center: CGPoint(x: 0.84, y: 0.18), radius: 0.72, color: RGB(0xC3CBD5), alpha: 0.45, screen: false),
                    Orb(center: CGPoint(x: 0.60, y: 0.55), radius: 0.60, color: RGB(0xDCE7F5), alpha: 0.50, screen: false)
                ],
                vignetteAlpha: 0.05)
        case .sunset:
            // Screen Studio signature: warm amber -> coral rose -> dusk violet.
            return Palette(
                base: [RGB(0xFFB752), RGB(0xFF7E79), RGB(0x5E4BA8)],
                baseLocations: [0.0, 0.50, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.16, y: 0.84), radius: 0.82, color: RGB(0xFFD58A), alpha: 0.85, screen: false),
                    Orb(center: CGPoint(x: 0.84, y: 0.70), radius: 0.74, color: RGB(0xFF6B6B), alpha: 0.65, screen: false),
                    Orb(center: CGPoint(x: 0.82, y: 0.14), radius: 0.82, color: RGB(0x6D4FD8), alpha: 0.66, screen: false),
                    Orb(center: CGPoint(x: 0.16, y: 0.14), radius: 0.58, color: RGB(0xB25CFF), alpha: 0.42, screen: true)
                ],
                vignetteAlpha: 0.10)
        case .sage:
            // Morandi sage -> eucalyptus mist -> soft celadon.
            return Palette(
                base: [RGB(0xD4E1CD), RGB(0xB6D1C1), RGB(0xE3F1E9)],
                baseLocations: [0.0, 0.52, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.20, y: 0.82), radius: 0.78, color: RGB(0xC4DABD), alpha: 0.85, screen: false),
                    Orb(center: CGPoint(x: 0.82, y: 0.26), radius: 0.76, color: RGB(0x9CC6B1), alpha: 0.62, screen: false),
                    Orb(center: CGPoint(x: 0.54, y: 0.94), radius: 0.56, color: RGB(0xF1F9F3), alpha: 0.72, screen: false),
                    Orb(center: CGPoint(x: 0.88, y: 0.86), radius: 0.52, color: RGB(0xCBE9DB), alpha: 0.55, screen: false)
                ],
                vignetteAlpha: 0.05)
        case .lavender:
            // Soft pearl -> frosted lavender -> twilight periwinkle.
            return Palette(
                base: [RGB(0xF7F3FD), RGB(0xD8CCF5), RGB(0x8F95DC)],
                baseLocations: [0.0, 0.52, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.24, y: 0.84), radius: 0.80, color: RGB(0xFCFAFF), alpha: 0.88, screen: false),
                    Orb(center: CGPoint(x: 0.78, y: 0.76), radius: 0.74, color: RGB(0xC5B0F2), alpha: 0.68, screen: false),
                    Orb(center: CGPoint(x: 0.86, y: 0.18), radius: 0.80, color: RGB(0x7B83D8), alpha: 0.60, screen: false),
                    Orb(center: CGPoint(x: 0.16, y: 0.16), radius: 0.58, color: RGB(0xE9DFFF), alpha: 0.55, screen: false)
                ],
                vignetteAlpha: 0.07)
        case .cream:
            // Warm ivory -> champagne gold -> soft sand (reading/journal apps).
            return Palette(
                base: [RGB(0xFFF9EE), RGB(0xF2DDB6), RGB(0xE2C594)],
                baseLocations: [0.0, 0.52, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.20, y: 0.84), radius: 0.82, color: RGB(0xFFFDF6), alpha: 0.90, screen: false),
                    Orb(center: CGPoint(x: 0.82, y: 0.74), radius: 0.74, color: RGB(0xF6D79C), alpha: 0.62, screen: false),
                    Orb(center: CGPoint(x: 0.80, y: 0.16), radius: 0.74, color: RGB(0xE7BF87), alpha: 0.50, screen: false),
                    Orb(center: CGPoint(x: 0.14, y: 0.18), radius: 0.56, color: RGB(0xFFE9C4), alpha: 0.55, screen: false)
                ],
                vignetteAlpha: 0.06)
        case .meshIndigo:
            // Keynote-style fluid mesh: deep indigo + royal violet + cyan-mist glows.
            return Palette(
                base: [RGB(0x0B0F35), RGB(0x1B1C64), RGB(0x2A1B6E)],
                baseLocations: [0.0, 0.50, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.18, y: 0.80), radius: 0.86, color: RGB(0x4F46E5), alpha: 0.86, screen: true),
                    Orb(center: CGPoint(x: 0.82, y: 0.24), radius: 0.88, color: RGB(0x8B5CF6), alpha: 0.72, screen: true),
                    Orb(center: CGPoint(x: 0.62, y: 0.92), radius: 0.66, color: RGB(0x38BDF8), alpha: 0.60, screen: true),
                    Orb(center: CGPoint(x: 0.10, y: 0.12), radius: 0.62, color: RGB(0x22D3EE), alpha: 0.48, screen: true),
                    Orb(center: CGPoint(x: 0.50, y: 0.50), radius: 0.60, color: RGB(0x6366F1), alpha: 0.32, screen: true)
                ],
                vignetteAlpha: 0.30)
        }
    }
}

// MARK: - Frame compositor

nonisolated enum VideoFrameCompositor {
    static let colorSpace = VideoBackdropRenderer.colorSpace

    /// Renders a single source frame over the cached backdrop into an existing
    /// BGRA CVPixelBuffer. Zero Apple-main-thread requirements; safe off-main.
    static func render(
        source: CGImage,
        backdrop: CGImage,
        plan: VideoBeautifyPlan,
        rotationQuarterTurns: Int = 0,
        includeShadow: Bool = true,
        intoPixelBuffer pixelBuffer: CVPixelBuffer
    ) -> Bool {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return false }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(data: base, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: colorSpace, bitmapInfo: bitmapInfo) else {
            return false
        }
        draw(source: source, backdrop: backdrop, plan: plan,
             rotationQuarterTurns: rotationQuarterTurns,
             includeShadow: includeShadow, in: ctx)
        return true
    }

    /// Renders a single composited frame as a standalone CGImage (used by GIF export).
    static func compose(
        source: CGImage,
        backdrop: CGImage,
        plan: VideoBeautifyPlan,
        rotationQuarterTurns: Int = 0,
        includeShadow: Bool = true
    ) -> CGImage? {
        let width = max(1, Int(plan.outputSize.width.rounded()))
        let height = max(1, Int(plan.outputSize.height.rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        draw(source: source, backdrop: backdrop, plan: plan,
             rotationQuarterTurns: rotationQuarterTurns,
             includeShadow: includeShadow, in: ctx)
        return ctx.makeImage()
    }

    private static func draw(
        source: CGImage,
        backdrop: CGImage,
        plan: VideoBeautifyPlan,
        rotationQuarterTurns: Int,
        includeShadow: Bool,
        in ctx: CGContext
    ) {
        let canvasWidth = CGFloat(ctx.width)
        let canvasHeight = CGFloat(ctx.height)
        ctx.interpolationQuality = .high
        ctx.draw(backdrop, in: CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))

        let rect = plan.windowRect
        let corner = min(plan.cornerRadius, min(rect.width, rect.height) * 0.5)
        let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

        if includeShadow {
            ctx.saveGState()
            let shadowColor = CGColor(colorSpace: colorSpace,
                                      components: [0, 0, 0, plan.shadowOpacity])!
            ctx.setShadow(offset: plan.shadowOffset, blur: plan.shadowBlur, color: shadowColor)
            ctx.setFillColor(CGColor(colorSpace: colorSpace, components: [0.06, 0.06, 0.09, 1.0])!)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        let drawable = rotationQuarterTurns % 4 == 0 ? source : (oriented(source, quarterTurns: rotationQuarterTurns) ?? source)

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(drawable, in: rect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.22])!)
        ctx.setLineWidth(plan.hairlineWidth)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func oriented(_ image: CGImage, quarterTurns: Int) -> CGImage? {
        let q = ((quarterTurns % 4) + 4) % 4
        if q == 0 { return image }
        let w = image.width
        let h = image.height
        let width = q % 2 == 0 ? w : h
        let height = q % 2 == 0 ? h : w
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        ctx.rotate(by: -CGFloat(q) * .pi / 2)
        ctx.draw(image, in: CGRect(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2,
                                   width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }
}

// MARK: - Exporter

nonisolated enum VideoBeautifyExporter {
    static func export(
        input: URL,
        output: URL,
        options: VideoBeautifyOptions = VideoBeautifyOptions(),
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> VideoBeautifyResult {
        guard FileManager.default.fileExists(atPath: input.path) else {
            throw VideoBeautifyError.inputNotFound
        }
        let asset = AVURLAsset(url: input)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else { throw VideoBeautifyError.noVideoTrack }
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let assetDuration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(assetDuration)
        let naturalSize = try await videoTrack.load(.naturalSize)
        let transform = try await videoTrack.load(.preferredTransform)
        let nominalFrameRate = try await videoTrack.load(.nominalFrameRate)

        let transformed = naturalSize.applying(transform)
        let displaySize = CGSize(width: max(2, abs(transformed.width)),
                                 height: max(2, abs(transformed.height)))
        let rotation = rotationQuarterTurns(from: transform)

        let trim = try VideoBeautifyMath.resolveTrimRange(
            duration: durationSeconds.isFinite ? durationSeconds : 0,
            trimStart: options.trimStart,
            trimEnd: options.trimEnd
        )
        let trimmedDuration = trim.upperBound - trim.lowerBound

        let plan = VideoBeautifyMath.plan(
            sourceSize: displaySize,
            aspect: options.aspect,
            preset: options.preset
        )
        let backdrop: CGImage
        if let backdropImageURL = options.backdropImageURL {
            backdrop = try VideoBackdropRenderer.renderCustomImage(
                at: backdropImageURL,
                blurRadius: options.backdropBlurRadius,
                size: plan.outputSize
            )
        } else {
            guard let presetBackdrop = VideoBackdropRenderer.render(preset: options.backdrop, size: plan.outputSize) else {
                throw VideoBeautifyError.rendererUnavailable
            }
            backdrop = presetBackdrop
        }

        let outputURL = output
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)

        let result: VideoBeautifyResult
        if options.preset == .gif {
            result = try await exportGIF(
                asset: asset,
                videoTrack: videoTrack,
                plan: plan,
                backdrop: backdrop,
                rotation: rotation,
                trim: trim,
                duration: trimmedDuration,
                options: options,
                output: outputURL,
                progress: progress
            )
        } else {
            result = try await exportMovie(
                asset: asset,
                videoTrack: videoTrack,
                hasAudio: !audioTracks.isEmpty,
                sourceFrameRate: Double(nominalFrameRate),
                plan: plan,
                backdrop: backdrop,
                rotation: rotation,
                trim: trim,
                duration: trimmedDuration,
                options: options,
                output: outputURL,
                progress: progress
            )
        }
        progress?(1.0)
        return result
    }

    static func rotationQuarterTurns(from transform: CGAffineTransform) -> Int {
        let angle = atan2(transform.b, transform.a)
        let degrees = Int((angle * 180.0 / .pi).rounded())
        let quarter = Int((Double(degrees) / 90.0).rounded())
        return ((quarter % 4) + 4) % 4
    }

    // MARK: Movie (MP4)

    private static func exportMovie(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        hasAudio: Bool,
        sourceFrameRate: Double,
        plan: VideoBeautifyPlan,
        backdrop: CGImage,
        rotation: Int,
        trim: ClosedRange<TimeInterval>,
        duration: TimeInterval,
        options: VideoBeautifyOptions,
        output: URL,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> VideoBeautifyResult {
        let fps = sourceFrameRate.isFinite && sourceFrameRate >= 1 ? min(sourceFrameRate, 60) : 30
        var attempts = 0
        var bitrateScale = 1.0

        while true {
            attempts += 1
            let staged = output.deletingLastPathComponent()
                .appendingPathComponent(".lumicat-export-\(UUID().uuidString).mp4")
            let videoBitrate: Int
            let audioBitrate: Int
            if options.preset == .social {
                videoBitrate = Int(Double(VideoBeautifyMath.socialTargetBitrate(
                    duration: duration,
                    hasAudio: hasAudio
                )) * bitrateScale)
                audioBitrate = hasAudio ? VideoBeautifyMath.socialAudioBitrate : 0
            } else {
                videoBitrate = VideoBeautifyMath.masterBitrate(outputSize: plan.outputSize, frameRate: fps)
                audioBitrate = hasAudio ? VideoBeautifyMath.masterAudioBitrate : 0
            }
            do {
                try await encodeMovie(
                    asset: asset,
                    videoTrack: videoTrack,
                    hasAudio: hasAudio,
                    plan: plan,
                    backdrop: backdrop,
                    rotation: rotation,
                    trim: trim,
                    duration: duration,
                    videoBitrate: max(48_000, videoBitrate),
                    audioBitrate: audioBitrate,
                    includeShadow: options.includeShadow,
                    staged: staged,
                    progress: progress
                )
            } catch {
                try? FileManager.default.removeItem(at: staged)
                throw error
            }

            let size = (try? FileManager.default.attributesOfItem(atPath: staged.path)[.size] as? NSNumber)?.int64Value ?? 0
            // Social guarantee: if VBR overshoot pushes past the byte budget, re-encode leaner.
            if options.preset == .social && size > Int64(VideoBeautifyMath.socialByteBudget + 100_000) && attempts < 3 {
                try? FileManager.default.removeItem(at: staged)
                bitrateScale *= 0.78
                continue
            }

            if FileManager.default.fileExists(atPath: output.path) {
                _ = try FileManager.default.replaceItemAt(output, withItemAt: staged)
            } else {
                try FileManager.default.moveItem(at: staged, to: output)
            }
            let frameCount = Int((duration * fps).rounded())
            return VideoBeautifyResult(
                url: output,
                width: Int(plan.outputSize.width),
                height: Int(plan.outputSize.height),
                duration: duration,
                frameCount: frameCount,
                byteSize: size,
                preset: options.preset,
                aspect: options.aspect,
                backdrop: options.backdrop
            )
        }
    }

    private static func encodeMovie(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        hasAudio: Bool,
        plan: VideoBeautifyPlan,
        backdrop: CGImage,
        rotation: Int,
        trim: ClosedRange<TimeInterval>,
        duration: TimeInterval,
        videoBitrate: Int,
        audioBitrate: Int,
        includeShadow: Bool,
        staged: URL,
        progress: (@Sendable (Double) -> Void)?
    ) async throws {
        defer { cleanupSidecars(for: staged) }
        let width = max(2, Int(plan.outputSize.width.rounded()))
        let height = max(2, Int(plan.outputSize.height.rounded()))
        let writer = try AVAssetWriter(outputURL: staged, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: videoBitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 60,
                AVVideoAllowFrameReorderingKey: true
            ]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
        )
        guard writer.canAdd(videoInput) else { throw VideoBeautifyError.writerFailed("video input rejected") }
        writer.add(videoInput)

        let reader = try AVAssetReader(asset: asset)
        let videoOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
        )
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw VideoBeautifyError.writerFailed("video reader rejected") }
        reader.add(videoOutput)

        var audioInput: AVAssetWriterInput?
        var audioOutput: AVAssetReaderTrackOutput?
        if hasAudio, let audioTrack = try await asset.loadTracks(withMediaType: .audio).first {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: audioBitrate
            ]
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            input.expectsMediaDataInRealTime = false
            if writer.canAdd(input) {
                writer.add(input)
                let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsNonInterleaved: false,
                    AVSampleRateKey: 44_100,
                    AVNumberOfChannelsKey: 2
                ])
                if reader.canAdd(output) {
                    reader.add(output)
                    audioInput = input
                    audioOutput = output
                } else {
                    writer.cancelWriting()
                    throw VideoBeautifyError.writerFailed("audio reader rejected")
                }
            }
        }

        let start = CMTime(seconds: trim.lowerBound, preferredTimescale: 600)
        let end = CMTime(seconds: trim.upperBound, preferredTimescale: 600)
        reader.timeRange = CMTimeRange(start: start, end: end)

        let cancellationGate = MovieEncodeCancellationGate()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let session = MovieEncodeSession(
                    writer: writer,
                    reader: reader,
                    videoOutput: videoOutput,
                    videoInput: videoInput,
                    adaptor: adaptor,
                    audioOutput: audioOutput,
                    audioInput: audioInput,
                    plan: plan,
                    backdrop: backdrop,
                    rotation: rotation,
                    includeShadow: includeShadow,
                    startTime: start,
                    totalDuration: duration,
                    progress: progress
                ) { result in
                    switch result {
                    case .success: continuation.resume()
                    case .failure(let error): continuation.resume(throwing: error)
                    }
                }
                cancellationGate.attach(session)
                session.start()
            }
        } onCancel: {
            cancellationGate.cancel()
        }
    }

    /// AVAssetWriter's faststart optimization leaves hidden `.sb-*` safe-save
    /// sidecar files next to the staged output. Remove those staging artifacts
    /// so only the final movie remains in the user's directory.
    private static func cleanupSidecars(for staged: URL) {
        let directory = staged.deletingLastPathComponent()
        let prefix = staged.lastPathComponent + "."
        guard let items = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for item in items where item.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: item)
        }
    }

    // MARK: GIF (native ImageIO / CGImageDestination)

    private static func exportGIF(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        plan: VideoBeautifyPlan,
        backdrop: CGImage,
        rotation: Int,
        trim: ClosedRange<TimeInterval>,
        duration: TimeInterval,
        options: VideoBeautifyOptions,
        output: URL,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> VideoBeautifyResult {
        let staged = output.deletingLastPathComponent()
            .appendingPathComponent(".lumicat-export-\(UUID().uuidString).gif")

        let work = GIFEncodeWork(
            asset: asset,
            videoTrack: videoTrack,
            plan: plan,
            backdrop: backdrop,
            rotation: rotation,
            includeShadow: options.includeShadow,
            trim: trim,
            duration: duration,
            staged: staged,
            progress: progress
        )
        let frameCount: Int
        do {
            frameCount = try await Task.detached(priority: .userInitiated) { try work.run() }.value
        } catch {
            try? FileManager.default.removeItem(at: staged)
            throw error
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: staged.path)[.size] as? NSNumber)?.int64Value ?? 0
        if FileManager.default.fileExists(atPath: output.path) {
            _ = try FileManager.default.replaceItemAt(output, withItemAt: staged)
        } else {
            try FileManager.default.moveItem(at: staged, to: output)
        }
        return VideoBeautifyResult(
            url: output,
            width: Int(plan.outputSize.width),
            height: Int(plan.outputSize.height),
            duration: duration,
            frameCount: frameCount,
            byteSize: size,
            preset: .gif,
            aspect: options.aspect,
            backdrop: options.backdrop
        )
    }
}

// MARK: - Movie encode session (reader/writer pumps on a serial queue)

nonisolated private final class MovieEncodeCancellationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var session: MovieEncodeSession?
    private var isCancelled = false

    func attach(_ session: MovieEncodeSession) {
        lock.lock()
        self.session = session
        let shouldCancel = isCancelled
        lock.unlock()
        if shouldCancel {
            session.cancel()
        }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let activeSession = session
        lock.unlock()
        activeSession?.cancel()
    }
}

nonisolated private final class MovieEncodeSession: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.lumicat.video-beautify.encode")
    private let writer: AVAssetWriter
    private let reader: AVAssetReader
    private let videoOutput: AVAssetReaderTrackOutput
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let audioOutput: AVAssetReaderTrackOutput?
    private let audioInput: AVAssetWriterInput?
    private let plan: VideoBeautifyPlan
    private let backdrop: CGImage
    private let rotation: Int
    private let includeShadow: Bool
    private let startTime: CMTime
    private let totalDuration: TimeInterval
    private let progress: (@Sendable (Double) -> Void)?
    private let completion: (Result<Void, Error>) -> Void
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private var started = false
    private var videoDone = false
    private var audioDone = false
    private var finished = false
    private var lastProgress = -1.0

    init(
        writer: AVAssetWriter,
        reader: AVAssetReader,
        videoOutput: AVAssetReaderTrackOutput,
        videoInput: AVAssetWriterInput,
        adaptor: AVAssetWriterInputPixelBufferAdaptor,
        audioOutput: AVAssetReaderTrackOutput?,
        audioInput: AVAssetWriterInput?,
        plan: VideoBeautifyPlan,
        backdrop: CGImage,
        rotation: Int,
        includeShadow: Bool,
        startTime: CMTime,
        totalDuration: TimeInterval,
        progress: (@Sendable (Double) -> Void)?,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        self.writer = writer
        self.reader = reader
        self.videoOutput = videoOutput
        self.videoInput = videoInput
        self.adaptor = adaptor
        self.audioOutput = audioOutput
        self.audioInput = audioInput
        self.plan = plan
        self.backdrop = backdrop
        self.rotation = rotation
        self.includeShadow = includeShadow
        self.startTime = startTime
        self.totalDuration = max(totalDuration, 0.01)
        self.progress = progress
        self.completion = completion
    }

    func start() {
        queue.async { [self] in
            guard !finished else { return }
            guard writer.startWriting() else {
                complete(.failure(writer.error ?? VideoBeautifyError.writerFailed("could not start writer")))
                return
            }
            writer.startSession(atSourceTime: startTime)
            guard reader.startReading() else {
                complete(.failure(reader.error ?? VideoBeautifyError.unreadableVideo))
                return
            }
            started = true
            videoInput.requestMediaDataWhenReady(on: queue) { [self] in
                pumpVideo()
            }
            if let audioInput {
                audioInput.requestMediaDataWhenReady(on: queue) { [self] in
                    pumpAudio()
                }
            } else {
                audioDone = true
            }
        }
    }

    func cancel() {
        queue.async { [self] in
            complete(.failure(CancellationError()))
        }
    }

    private enum PumpOutcome {
        case nextSample
        case endOfTrack
        case failed(Error)
    }

    private func pumpVideo() {
        while videoInput.isReadyForMoreMediaData && !finished {
            let outcome: PumpOutcome = autoreleasepool {
                guard let sample = videoOutput.copyNextSampleBuffer() else {
                    return .endOfTrack
                }
                let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                guard let imageBuffer = CMSampleBufferGetImageBuffer(sample) else {
                    return .nextSample
                }
                let ciImage = CIImage(cvPixelBuffer: imageBuffer)
                guard let source = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
                    return .failed(VideoBeautifyError.rendererUnavailable)
                }
                guard let pool = adaptor.pixelBufferPool else {
                    return .failed(VideoBeautifyError.writerFailed("pixel buffer pool unavailable"))
                }
                var bufferOut: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &bufferOut) == kCVReturnSuccess,
                      let pixelBuffer = bufferOut else {
                    return .failed(VideoBeautifyError.writerFailed("could not allocate frame buffer"))
                }
                guard VideoFrameCompositor.render(
                    source: source,
                    backdrop: backdrop,
                    plan: plan,
                    rotationQuarterTurns: rotation,
                    includeShadow: includeShadow,
                    intoPixelBuffer: pixelBuffer
                ) else {
                    return .failed(VideoBeautifyError.rendererUnavailable)
                }
                guard adaptor.append(pixelBuffer, withPresentationTime: pts) else {
                    return .failed(writer.error ?? VideoBeautifyError.writerFailed("frame append failed"))
                }
                reportProgress(pts: pts)
                return .nextSample
            }
            switch outcome {
            case .nextSample:
                continue
            case .endOfTrack:
                videoDone = true
                videoInput.markAsFinished()
                maybeFinish()
                return
            case .failed(let error):
                fail(error)
                return
            }
        }
    }

    private func pumpAudio() {
        guard let audioInput, let audioOutput else { return }
        while audioInput.isReadyForMoreMediaData && !finished {
            let outcome: PumpOutcome = autoreleasepool {
                guard let sample = audioOutput.copyNextSampleBuffer() else {
                    return .endOfTrack
                }
                if !audioInput.append(sample) {
                    return .failed(writer.error ?? VideoBeautifyError.writerFailed("audio append failed"))
                }
                return .nextSample
            }
            switch outcome {
            case .nextSample:
                continue
            case .endOfTrack:
                audioDone = true
                audioInput.markAsFinished()
                maybeFinish()
                return
            case .failed(let error):
                fail(error)
                return
            }
        }
    }

    private func reportProgress(pts: CMTime) {
        guard let progress else { return }
        let seconds = CMTimeGetSeconds(CMTimeSubtract(pts, startTime))
        guard seconds.isFinite else { return }
        let value = min(max(seconds / totalDuration, 0), 0.99)
        if value - lastProgress >= 0.01 {
            lastProgress = value
            progress(value)
        }
    }

    private func maybeFinish() {
        guard !finished, videoDone, audioDone else { return }
        finished = true
        writer.finishWriting { [self] in
            queue.async {
                if self.writer.status == .completed {
                    self.completion(.success(()))
                } else {
                    self.completion(.failure(self.writer.error ?? VideoBeautifyError.writerFailed("finish failed")))
                }
            }
        }
    }

    private func fail(_ error: Error) {
        complete(.failure(error))
    }

    private func complete(_ result: Result<Void, Error>) {
        guard !finished else { return }
        finished = true
        if reader.status == .reading { reader.cancelReading() }
        if writer.status == .writing || writer.status == .unknown { writer.cancelWriting() }
        completion(result)
    }
}

// MARK: - GIF work item (runs on a detached task)

nonisolated private final class GIFEncodeWork: @unchecked Sendable {
    private let asset: AVURLAsset
    private let videoTrack: AVAssetTrack
    private let plan: VideoBeautifyPlan
    private let backdrop: CGImage
    private let rotation: Int
    private let includeShadow: Bool
    private let trim: ClosedRange<TimeInterval>
    private let duration: TimeInterval
    private let staged: URL
    private let progress: (@Sendable (Double) -> Void)?
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    init(
        asset: AVURLAsset,
        videoTrack: AVAssetTrack,
        plan: VideoBeautifyPlan,
        backdrop: CGImage,
        rotation: Int,
        includeShadow: Bool,
        trim: ClosedRange<TimeInterval>,
        duration: TimeInterval,
        staged: URL,
        progress: (@Sendable (Double) -> Void)?
    ) {
        self.asset = asset
        self.videoTrack = videoTrack
        self.plan = plan
        self.backdrop = backdrop
        self.rotation = rotation
        self.includeShadow = includeShadow
        self.trim = trim
        self.duration = duration
        self.staged = staged
        self.progress = progress
    }

    func run() throws -> Int {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw VideoBeautifyError.unreadableVideo }
        reader.add(output)
        let start = CMTime(seconds: trim.lowerBound, preferredTimescale: 600)
        let end = CMTime(seconds: trim.upperBound, preferredTimescale: 600)
        reader.timeRange = CMTimeRange(start: start, end: end)
        guard reader.startReading() else { throw reader.error ?? VideoBeautifyError.unreadableVideo }

        let fps = VideoBeautifyMath.gifFrameRate
        let targetTimes = VideoBeautifyMath.gifSampleTimes(start: trim.lowerBound, end: trim.upperBound, fps: fps)
        let frameDelay = 1.0 / fps

        guard let destination = CGImageDestinationCreateWithURL(
            staged as CFURL, UTType.gif.identifier as CFString, max(1, targetTimes.count), nil
        ) else {
            throw VideoBeautifyError.writerFailed("could not create GIF destination")
        }
        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(destination, fileProps as CFDictionary)
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frameDelay,
                kCGImagePropertyGIFUnclampedDelayTime: frameDelay
            ]
        ]

        var nextIndex = 0
        var appended = 0
        var lastProgress = -1.0
        let epsilon = frameDelay * 0.25

        while nextIndex < targetTimes.count {
            if Task.isCancelled {
                reader.cancelReading()
                throw CancellationError()
            }
            var reachedEnd = false
            autoreleasepool {
                guard let sample = output.copyNextSampleBuffer() else {
                    reachedEnd = true
                    return
                }
                let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))
                guard pts.isFinite, pts + epsilon >= targetTimes[nextIndex] else { return }
                guard let imageBuffer = CMSampleBufferGetImageBuffer(sample) else { return }
                let ciImage = CIImage(cvPixelBuffer: imageBuffer)
                guard let source = ciContext.createCGImage(ciImage, from: ciImage.extent) else { return }
                guard let composed = VideoFrameCompositor.compose(
                    source: source,
                    backdrop: backdrop,
                    plan: plan,
                    rotationQuarterTurns: rotation,
                    includeShadow: includeShadow
                ) else { return }
                CGImageDestinationAddImage(destination, composed, frameProps as CFDictionary)
                appended += 1
                // Advance past every target time this frame satisfies.
                while nextIndex < targetTimes.count && targetTimes[nextIndex] <= pts + epsilon {
                    nextIndex += 1
                }
                if let progress {
                    let value = min(max((pts - trim.lowerBound) / max(duration, 0.01), 0), 0.99)
                    if value - lastProgress >= 0.01 {
                        lastProgress = value
                        progress(value)
                    }
                }
            }
            if reachedEnd { break }
        }
        if reader.status == .reading {
            reader.cancelReading()
        }
        if reader.status == .failed { throw reader.error ?? VideoBeautifyError.unreadableVideo }
        guard appended > 0 else { throw VideoBeautifyError.noFramesExtracted }
        guard CGImageDestinationFinalize(destination) else {
            throw VideoBeautifyError.writerFailed("could not finalize GIF")
        }
        return appended
    }
}
