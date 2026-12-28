import Foundation

/// Maps the user-facing Transparency slider (`0.0...0.8`) to the backdrop fill opacity
/// layered on top of the behind-window `NSVisualEffectView`.
/// - `0.0` (0%)  -> `1.0`  (solid theme color)
/// - `0.35` (35%) -> `0.65` (balanced frosted glass)
/// - `0.8` (80%) -> `0.20` (crystal-clear frosted glass)
nonisolated enum GlassCapBackdropOpacity {
    static let minTransparency: Double = 0.0
    static let maxTransparency: Double = 0.8
    static let defaultTransparency: Double = 0.35

    static func clampedTransparency(_ raw: Double) -> Double {
        guard raw.isFinite else { return defaultTransparency }
        return min(maxTransparency, max(minTransparency, raw))
    }

    static func backdropFillOpacity(forTransparency transparency: Double) -> Double {
        1.0 - clampedTransparency(transparency)
    }
}
