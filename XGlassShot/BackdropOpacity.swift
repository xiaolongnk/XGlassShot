import Foundation

/// Maps the user-facing Transparency slider (`0.0...0.8`) to the backdrop tint
/// opacity layered on top of the behind-window `NSVisualEffectView`.
/// - `0.0` (0%)  -> `1.0`  (solid opaque theme color; user opted out of glass)
/// - `> 0.0`     -> translucent tint curve `max(0.06, (1 - t) * 0.45)`
/// - `0.45` (45%, default) -> `0.2475` (clearly frosted desktop refraction)
/// - `0.8` (80%) -> `0.09` (crystal-clear glass)
nonisolated enum GlassCapBackdropOpacity {
    static let minTransparency: Double = 0.0
    static let maxTransparency: Double = 0.8
    static let defaultTransparency: Double = 0.45
    static let minimumGlassTint: Double = 0.06
    static let glassTintScale: Double = 0.45

    static func clampedTransparency(_ raw: Double) -> Double {
        guard raw.isFinite else { return defaultTransparency }
        return min(maxTransparency, max(minTransparency, raw))
    }

    static func backdropFillOpacity(forTransparency transparency: Double) -> Double {
        let clamped = clampedTransparency(transparency)
        guard clamped > minTransparency else { return 1.0 }
        return max(minimumGlassTint, (1.0 - clamped) * glassTintScale)
    }
}
