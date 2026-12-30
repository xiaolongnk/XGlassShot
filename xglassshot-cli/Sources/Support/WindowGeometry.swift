import CoreGraphics
import Foundation

/// Clean JSON record for `xglassshot windows`.
struct WindowRecord: Codable, Equatable {
    let window_id: Int
    let app: String
    let title: String
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    let pid: Int

    var bounds: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    var area: CGFloat {
        CGFloat(max(0, width)) * CGFloat(max(0, height))
    }
}

/// A raw candidate from CGWindowList before eligibility filtering.
struct WindowCandidate: Equatable {
    let record: WindowRecord
    let layer: Int
    let order: Int
}

enum WindowMatcher {
    /// Normal app windows only: layer 0, non-empty bounds, an owning app name and PID.
    static func isEligible(_ candidate: WindowCandidate) -> Bool {
        guard candidate.layer == 0 else { return false }
        guard candidate.record.width > 0, candidate.record.height > 0 else { return false }
        guard candidate.record.pid > 0 else { return false }
        return !candidate.record.app.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Clean window list in the order supplied (front-to-back from CGWindowList).
    static func list(from candidates: [WindowCandidate]) -> [WindowRecord] {
        candidates.sorted { $0.order < $1.order }.filter(isEligible).map(\.record)
    }

    /// Case-insensitive substring match on the app/owner name. Chooses the largest
    /// visible matching window, breaking ties by front-to-back order.
    static func match(app query: String, in candidates: [WindowCandidate]) -> WindowRecord? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        let matches = candidates.filter { candidate in
            isEligible(candidate) && candidate.record.app.lowercased().contains(needle)
        }
        return matches.sorted { lhs, rhs in
            if lhs.record.area != rhs.record.area { return lhs.record.area > rhs.record.area }
            return lhs.order < rhs.order
        }.first?.record
    }

    /// Exact window id lookup restricted to visible normal app windows.
    static func match(windowID: Int, in candidates: [WindowCandidate]) -> WindowRecord? {
        candidates.filter { isEligible($0) && $0.record.window_id == windowID }
            .sorted { $0.order < $1.order }
            .first?.record
    }
}

/// A window candidate sourced from ScreenCaptureKit (`SCShareableContent`).
struct ScreenCaptureWindowCandidate: Equatable {
    let record: WindowRecord
    let bundleIdentifier: String
    let layer: Int
    let order: Int
    let isOnScreen: Bool

    init(
        record: WindowRecord,
        bundleIdentifier: String = "",
        layer: Int = 0,
        order: Int = 0,
        isOnScreen: Bool = true
    ) {
        self.record = record
        self.bundleIdentifier = bundleIdentifier
        self.layer = layer
        self.order = order
        self.isOnScreen = isOnScreen
    }
}

/// Pure selection logic for `--app` / `--window-id` single-window recording
/// backed by `SCShareableContent`. Keeps the choice deterministic and testable.
enum ScreenCaptureWindowSelector {
    static func isEligible(_ candidate: ScreenCaptureWindowCandidate) -> Bool {
        guard candidate.layer == 0, candidate.isOnScreen else { return false }
        guard candidate.record.width > 0, candidate.record.height > 0 else { return false }
        guard candidate.record.pid > 0 else { return false }
        let app = candidate.record.app.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundle = candidate.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return !app.isEmpty || !bundle.isEmpty
    }

    /// Matches an app by case-insensitive owner-name substring OR bundle
    /// identifier, then chooses its primary/largest visible normal window
    /// (ties broken by front-to-back order).
    static func match(app query: String, in candidates: [ScreenCaptureWindowCandidate]) -> WindowRecord? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        let matches = candidates.filter { candidate in
            guard isEligible(candidate) else { return false }
            let app = candidate.record.app.lowercased()
            let bundle = candidate.bundleIdentifier.lowercased()
            return app.contains(needle) || bundle == needle || bundle.contains(needle)
        }
        return matches.sorted { lhs, rhs in
            if lhs.record.area != rhs.record.area { return lhs.record.area > rhs.record.area }
            return lhs.order < rhs.order
        }.first?.record
    }

    static func match(windowID: Int, in candidates: [ScreenCaptureWindowCandidate]) -> WindowRecord? {
        candidates.filter { isEligible($0) && $0.record.window_id == windowID }
            .sorted { $0.order < $1.order }
            .first?.record
    }
}

enum CaptureGeometry {
    /// Expand a capture rectangle by `padding` points on every side.
    static func expanded(_ rect: CGRect, padding: CGFloat) -> CGRect {
        let p = max(0, padding)
        return CGRect(x: rect.minX - p, y: rect.minY - p,
                      width: rect.width + p * 2, height: rect.height + p * 2)
    }

    /// Clip a capture rectangle to a display boundary.
    static func clamped(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        rect.intersection(bounds)
    }

    /// Convert a window's global top-left rectangle to a display-local top-left
    /// region expanded by padding and clamped to the display.
    static func localRegion(window: CGRect, screenGlobal: CGRect, padding: CGFloat) -> CGRect {
        let local = expanded(window, padding: padding).intersection(screenGlobal)
        guard !local.isNull else { return .null }
        return CGRect(x: local.minX - screenGlobal.minX,
                      y: local.minY - screenGlobal.minY,
                      width: local.width,
                      height: local.height)
    }

    /// Pixel size of a transparent padded canvas around a captured window image.
    static func paddedPixelSize(windowPixels: CGSize, paddingPoints: CGFloat, scale: CGFloat) -> CGSize {
        let p = max(0, paddingPoints) * scale
        return CGSize(width: ceil(windowPixels.width + p * 2), height: ceil(windowPixels.height + p * 2))
    }
}

/// Output quality tiers. Recording uses `4k` (default) and `1080p`;
/// `low`/`high` remain accepted as legacy aliases.
enum PixelQuality: String, CaseIterable {
    case low = "low"
    case high = "high"
    case hd1080 = "1080p"
    case ultra4k = "4k"

    init?(cliValue: String) {
        switch cliValue.lowercased() {
        case "low": self = .low
        case "high": self = .high
        case "1080p", "1080", "fullhd", "fhd", "hd": self = .hd1080
        case "4k", "ultra", "ultra4k", "2160p", "uhd": self = .ultra4k
        default: return nil
        }
    }

    var label: String { rawValue }

    /// Studio recording tier used for true Retina pixel sizing and bitrate.
    var recordingTier: RecordingQualityTier {
        switch self {
        case .ultra4k, .high: return .ultra4k
        case .hd1080, .low: return .hd1080
        }
    }

    /// Scale factor for direct screen/display capture (pixels per point).
    func directCaptureScale(for logicalSize: CGSize) -> CGFloat {
        switch self {
        case .low: return 1.0
        case .high, .hd1080: return 2.0
        case .ultra4k:
            let longEdge = max(logicalSize.width, logicalSize.height)
            guard longEdge > 0 else { return 2.0 }
            return 3840.0 / longEdge
        }
    }
}

/// Geometry plan for beautify / backdrop compositing.
///
/// Input pixels are treated as a native 2x Retina capture:
/// - `low`  renders at 1x logical points (half input pixels) + padding in points
/// - `high` preserves native input pixels 1:1 + padding at 2x
/// - `4k`   scales the padded canvas so its long edge is exactly 3840 pixels
struct BeautifyLayout: Equatable {
    static let target4KLongEdge: CGFloat = 3840

    let outputSize: CGSize
    let windowRect: CGRect
    let scale: CGFloat
    let cornerRadius: CGFloat
    let shadowBlur: CGFloat
    let shadowOffset: CGSize

    static func plan(pixelSize: CGSize, padding: CGFloat, quality: PixelQuality) -> BeautifyLayout {
        let pad = max(0, padding)
        let logicalWidth = max(1, pixelSize.width / 2) + pad * 2
        let logicalHeight = max(1, pixelSize.height / 2) + pad * 2

        let scale: CGFloat
        switch quality {
        case .low: scale = 1.0
        case .high, .hd1080: scale = 2.0
        case .ultra4k: scale = target4KLongEdge / max(logicalWidth, logicalHeight)
        }

        var outWidth = (logicalWidth * scale).rounded()
        var outHeight = (logicalHeight * scale).rounded()
        if quality == .ultra4k {
            if logicalWidth >= logicalHeight {
                outWidth = target4KLongEdge
            } else {
                outHeight = target4KLongEdge
            }
        }
        outWidth = max(1, outWidth)
        outHeight = max(1, outHeight)

        let padPx = pad * scale
        let windowW = max(1, (pixelSize.width / 2) * scale)
        let windowH = max(1, (pixelSize.height / 2) * scale)
        let rect = CGRect(x: padPx, y: padPx, width: windowW, height: windowH)

        return BeautifyLayout(
            outputSize: CGSize(width: outWidth, height: outHeight),
            windowRect: rect,
            scale: scale,
            cornerRadius: 22 * scale,
            shadowBlur: 42 * scale,
            shadowOffset: CGSize(width: 0, height: -14 * scale)
        )
    }
}
