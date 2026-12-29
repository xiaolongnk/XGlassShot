import CoreGraphics
import Foundation

/// v2.1 studio recording quality tiers: 4K Ultra HD (default) and 1080p Full HD.
nonisolated enum RecordingQualityTier: String, CaseIterable, Codable, Sendable {
    case hd1080 = "1080p"
    case ultra4k = "4k"

    init?(cliValue: String) {
        switch cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "4k", "2160p", "uhd", "ultra", "ultra4k", "high", "highquality":
            self = .ultra4k
        case "1080p", "1080", "fullhd", "fhd", "hd", "low", "efficiency":
            self = .hd1080
        default:
            return nil
        }
    }

    var title: String {
        switch self {
        case .ultra4k: return "4K Ultra HD"
        case .hd1080: return "1080p Full HD"
        }
    }

    var shortTitle: String {
        switch self {
        case .ultra4k: return "4K"
        case .hd1080: return "1080p"
        }
    }

    /// Maximum output pixel box for the tier.
    var maxPixelSize: CGSize {
        switch self {
        case .ultra4k: return CGSize(width: 3840, height: 2160)
        case .hd1080: return CGSize(width: 1920, height: 1080)
        }
    }

    /// Inclusive target H.264 High Profile bitrate range in bits per second.
    var bitrateRange: ClosedRange<Int> {
        switch self {
        case .ultra4k: return 24_000_000...35_000_000
        case .hd1080: return 12_000_000...16_000_000
        }
    }

    var bitrateRangeMbpsText: String {
        switch self {
        case .ultra4k: return "24–35 Mbps"
        case .hd1080: return "12–16 Mbps"
        }
    }
}

nonisolated enum RecordingSpec {
    /// AAC output format for system audio + microphone mixed into one track.
    static let audioSampleRate: Double = 48_000
    static let audioChannelCount: Int = 2
    static let audioBitrate: Int = 192_000
    static let audioBitsPerChannel: Int = 16
    static let audioBytesPerFrame: Int = audioChannelCount * (audioBitsPerChannel / 8)

    static func evenFloor(_ value: CGFloat) -> CGFloat {
        let floored = floor(max(2, value))
        let asInt = Int(floored)
        return CGFloat(asInt % 2 == 0 ? asInt : max(2, asInt - 1))
    }

    /// Computes the true Retina physical-pixel capture size for a logical
    /// (point) capture region: `logical × backingScaleFactor`, capped cleanly
    /// inside the tier's pixel box (3840×2160 for 4K, 1920×1080 for 1080p)
    /// while preserving aspect ratio and keeping even dimensions.
    static func targetPixelSize(
        logicalSize: CGSize,
        backingScale: CGFloat,
        tier: RecordingQualityTier
    ) -> CGSize {
        let width = logicalSize.width.isFinite && logicalSize.width >= 1 ? logicalSize.width : 1280
        let height = logicalSize.height.isFinite && logicalSize.height >= 1 ? logicalSize.height : 720
        let scale = backingScale.isFinite && backingScale >= 1 ? min(backingScale, 4) : 2
        let physicalWidth = width * scale
        let physicalHeight = height * scale
        let cap = tier.maxPixelSize
        let fit = min(1.0, cap.width / physicalWidth, cap.height / physicalHeight)
        return CGSize(
            width: evenFloor(physicalWidth * fit),
            height: evenFloor(physicalHeight * fit)
        )
    }

    /// H.264 High Profile average bitrate for a tier, always inside its
    /// 24–35 Mbps (4K) or 12–16 Mbps (1080p) studio envelope.
    static func videoBitrate(pixelSize: CGSize, fps: Int, tier: RecordingQualityTier) -> Int {
        let pixels = max(1.0, Double(max(pixelSize.width, 2) * max(pixelSize.height, 2)))
        let clampedFPS = max(15, min(fps, 120))
        let fpsFactor = clampedFPS >= 60 ? 1.25 : (clampedFPS <= 30 ? 1.0 : 1.12)
        let range = tier.bitrateRange
        let target: Double
        switch tier {
        case .ultra4k:
            // 3840×2160 @ 30fps ≈ 24.9 Mbps, @ 60fps ≈ 31.1 Mbps.
            target = pixels * 3.0 * fpsFactor
        case .hd1080:
            // 1920×1080 @ 30fps ≈ 12.4 Mbps, @ 60fps ≈ 15.5 Mbps.
            target = pixels * 6.0 * fpsFactor
        }
        return Int(min(max(target, Double(range.lowerBound)), Double(range.upperBound)).rounded())
    }

    /// Parses a display backing scale defensively; Retina defaults to 2x when absent.
    static func normalizedBackingScale(_ raw: CGFloat?) -> CGFloat {
        guard let raw, raw.isFinite, raw >= 1 else { return 2.0 }
        return min(raw, 4.0)
    }
}
