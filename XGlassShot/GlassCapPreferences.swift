import Foundation

/// Pure, testable preferences shared by the app and CaptureCore unit tests.
nonisolated enum GlassCapPreferences {
    static let clickHistoryToCopyKey = "clickHistoryToCopy"
    static let textClipboardLimitKey = "textClipboardHistoryLimit"
    static let onboardingCompletedKey = "hasCompletedOnboardingV1"
    static let showHistorySidebarKey = "showHistorySidebar"
    static let showClipboardSidebarKey = "showClipboardSidebar"
    static let annotationToolKey = "annotationTool"

    static let defaultShowHistorySidebar = true
    static let defaultShowClipboardSidebar = true
    static let defaultTextClipboardLimit = 200
    static let supportedTextClipboardLimits = [100, 200, 500, 1000]
    static let defaultAnnotationTool: AnnotationTool = .rectangle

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

    /// Annotation tool active when a new overlay opens. Defaults to Rectangle
    /// so drawing inside a fresh selection works without an extra click;
    /// explicit tool choices persist across launches and overlays.
    static func annotationTool(in defaults: UserDefaults = .standard) -> AnnotationTool {
        guard let raw = defaults.string(forKey: annotationToolKey),
              let tool = AnnotationTool(rawValue: raw) else {
            return defaultAnnotationTool
        }
        return tool
    }

    static func setAnnotationTool(_ tool: AnnotationTool, in defaults: UserDefaults = .standard) {
        defaults.set(tool.rawValue, forKey: annotationToolKey)
    }

    // MARK: - Studio Recording Preferences

    static let hideCursorWhileRecordingKey = "recordingHideCursor"
    static let recordSystemAudioKey = "recordingSystemAudio"
    static let recordMicrophoneKey = "recordingMicrophone"
    static let micNoiseSuppressionKey = "recordingMicNoiseSuppression"
    static let recordingFrameRateKey = "recordingFrameRate"

    static let defaultHideCursorWhileRecording = false
    static let defaultRecordSystemAudio = false
    static let defaultRecordMicrophone = false
    static let defaultMicNoiseSuppression = true
    static let defaultRecordingFrameRate = 60
    static let supportedRecordingFrameRates = [30, 60]

    /// Apple voice processing + 80 Hz high-pass/noise gate is ON by default
    /// whenever microphone capture is enabled; users can opt out to raw mic.
    static func micNoiseSuppressionEnabled(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: micNoiseSuppressionKey) != nil else {
            return defaultMicNoiseSuppression
        }
        return defaults.bool(forKey: micNoiseSuppressionKey)
    }

    static func setMicNoiseSuppressionEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: micNoiseSuppressionKey)
    }

    static func recordsMicrophone(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: recordMicrophoneKey) != nil else {
            return defaultRecordMicrophone
        }
        return defaults.bool(forKey: recordMicrophoneKey)
    }

    static func setRecordsMicrophone(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: recordMicrophoneKey)
    }

    static func hidesCursorWhileRecording(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: hideCursorWhileRecordingKey) != nil else {
            return defaultHideCursorWhileRecording
        }
        return defaults.bool(forKey: hideCursorWhileRecordingKey)
    }

    static func setHidesCursorWhileRecording(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: hideCursorWhileRecordingKey)
    }

    static func recordsSystemAudio(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: recordSystemAudioKey) != nil else {
            return defaultRecordSystemAudio
        }
        return defaults.bool(forKey: recordSystemAudioKey)
    }

    static func setRecordsSystemAudio(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: recordSystemAudioKey)
    }

    static func normalizedRecordingFrameRate(_ value: Int) -> Int {
        supportedRecordingFrameRates.contains(value) ? value : defaultRecordingFrameRate
    }

    static func recordingFrameRate(in defaults: UserDefaults = .standard) -> Int {
        guard defaults.object(forKey: recordingFrameRateKey) != nil else {
            return defaultRecordingFrameRate
        }
        return normalizedRecordingFrameRate(defaults.integer(forKey: recordingFrameRateKey))
    }

    static func setRecordingFrameRate(_ value: Int, in defaults: UserDefaults = .standard) {
        defaults.set(normalizedRecordingFrameRate(value), forKey: recordingFrameRateKey)
    }

    // MARK: - Clean Window + Studio Backdrop (v2.2)

    static let cleanStudioBackdropKey = "recordingCleanStudioBackdrop"
    static let studioBackdropPresetKey = "recordingStudioBackdropPreset"
    static let studioBackdropImagePathKey = "recordingStudioBackdropImagePath"
    static let studioBackdropImageNameKey = "recordingStudioBackdropImageName"
    static let defaultCleanStudioBackdrop = false
    static let defaultStudioBackdrop: VideoBackdrop = .clean
    /// All 12 curated studio presets shown in the 6×2 swatch grid.
    static let studioBackdropPresets: [VideoBackdrop] = VideoBackdrop.allCases

    /// When enabled, finished GUI MOV recordings are composited onto LumiCat's
    /// studio stage (rounded window frame, soft shadow, balanced padding).
    static func cleanStudioBackdropEnabled(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: cleanStudioBackdropKey) != nil else {
            return defaultCleanStudioBackdrop
        }
        return defaults.bool(forKey: cleanStudioBackdropKey)
    }

    static func setCleanStudioBackdropEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: cleanStudioBackdropKey)
    }

    static func studioBackdrop(in defaults: UserDefaults = .standard) -> VideoBackdrop {
        guard let raw = defaults.string(forKey: studioBackdropPresetKey),
              let preset = VideoBackdrop(cliValue: raw),
              studioBackdropPresets.contains(preset) else {
            return defaultStudioBackdrop
        }
        return preset
    }

    static func setStudioBackdrop(_ preset: VideoBackdrop, in defaults: UserDefaults = .standard) {
        let normalized = studioBackdropPresets.contains(preset) ? preset : defaultStudioBackdrop
        defaults.set(normalized.rawValue, forKey: studioBackdropPresetKey)
    }

    /// Optional custom wallpaper image path overriding the preset gradient.
    /// Stored as an absolute path; `nil`/empty means preset mode.
    static func studioBackdropImagePath(in defaults: UserDefaults = .standard) -> String? {
        guard let raw = defaults.string(forKey: studioBackdropImagePathKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return raw
    }

    static func setStudioBackdropImagePath(_ path: String?, in defaults: UserDefaults = .standard) {
        let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            defaults.removeObject(forKey: studioBackdropImagePathKey)
            defaults.removeObject(forKey: studioBackdropImageNameKey)
        } else {
            defaults.set(trimmed, forKey: studioBackdropImagePathKey)
        }
    }

    static func studioBackdropImageName(in defaults: UserDefaults = .standard) -> String? {
        guard let raw = defaults.string(forKey: studioBackdropImageNameKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return studioBackdropImagePath(in: defaults).map { ($0 as NSString).lastPathComponent }
        }
        return raw
    }

    static func setStudioBackdropImageName(_ name: String?, in defaults: UserDefaults = .standard) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            defaults.removeObject(forKey: studioBackdropImageNameKey)
        } else {
            defaults.set(trimmed, forKey: studioBackdropImageNameKey)
        }
    }

    /// Resolves a readable custom Studio Backdrop image URL, falling back to the
    /// sandbox-managed store or `nil` (preset mode) if an external file moved or lost
    /// Powerbox read access after restart.
    static func resolvedStudioBackdropImageURL(
        in defaults: UserDefaults = .standard,
        managedStore: BackgroundImageStore = .studioBackdropStore
    ) -> URL? {
        guard let path = studioBackdropImagePath(in: defaults) else { return nil }
        let candidate = URL(fileURLWithPath: path)
        if FileManager.default.isReadableFile(atPath: candidate.path),
           CaptureThumbnail.image(at: candidate, maxPixelSize: 64) != nil {
            return candidate
        }
        let managed = managedStore.imageURL
        if FileManager.default.isReadableFile(atPath: managed.path),
           CaptureThumbnail.image(at: managed, maxPixelSize: 64) != nil {
            return managed
        }
        return nil
    }

    static func hasCompletedOnboarding(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: onboardingCompletedKey)
    }

    static func setOnboardingCompleted(_ completed: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(completed, forKey: onboardingCompletedKey)
    }
}
