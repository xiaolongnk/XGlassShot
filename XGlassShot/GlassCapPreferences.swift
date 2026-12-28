import Foundation

/// Pure, testable preferences shared by the app and CaptureCore unit tests.
nonisolated enum GlassCapPreferences {
    static let clickHistoryToCopyKey = "clickHistoryToCopy"
    static let textClipboardLimitKey = "textClipboardHistoryLimit"
    static let onboardingCompletedKey = "hasCompletedOnboardingV1"
    static let showHistorySidebarKey = "showHistorySidebar"
    static let showClipboardSidebarKey = "showClipboardSidebar"

    static let defaultShowHistorySidebar = true
    static let defaultShowClipboardSidebar = true
    static let defaultTextClipboardLimit = 200
    static let supportedTextClipboardLimits = [100, 200, 500, 1000]

    /// Single-clicking a capture history card copies it by default.
    static func clickHistoryToCopy(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: clickHistoryToCopyKey) != nil else { return true }
        return defaults.bool(forKey: clickHistoryToCopyKey)
    }

    static func setClickHistoryToCopy(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: clickHistoryToCopyKey)
    }

    static func normalizedTextClipboardLimit(_ value: Int) -> Int {
        supportedTextClipboardLimits.contains(value) ? value : defaultTextClipboardLimit
    }

    static func textClipboardLimit(in defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: textClipboardLimitKey) != nil else {
            return defaultTextClipboardLimit
        }
        return normalizedTextClipboardLimit(defaults.integer(forKey: textClipboardLimitKey))
    }

    static func setTextClipboardLimit(_ value: Int, in defaults: UserDefaults = .standard) {
        defaults.set(normalizedTextClipboardLimit(value), forKey: textClipboardLimitKey)
    }

    /// Left History sidebar is visible by default; explicit user choice persists.
    static func showHistorySidebar(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: showHistorySidebarKey) != nil else {
            return defaultShowHistorySidebar
        }
        return defaults.bool(forKey: showHistorySidebarKey)
    }

    static func setShowHistorySidebar(_ visible: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(visible, forKey: showHistorySidebarKey)
    }

    /// Right Clipboard sidebar is visible by default; explicit user choice persists.
    static func showClipboardSidebar(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: showClipboardSidebarKey) != nil else {
            return defaultShowClipboardSidebar
        }
        return defaults.bool(forKey: showClipboardSidebarKey)
    }

    static func setShowClipboardSidebar(_ visible: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(visible, forKey: showClipboardSidebarKey)
    }

    static func hasCompletedOnboarding(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: onboardingCompletedKey)
    }

    static func setOnboardingCompleted(_ completed: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(completed, forKey: onboardingCompletedKey)
    }
}
