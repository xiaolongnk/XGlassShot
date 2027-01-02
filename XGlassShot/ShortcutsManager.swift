import Foundation
import AppKit
import SwiftUI
import Carbon.HIToolbox
import KeyboardShortcuts
import Combine

// MARK: - Recording Mode

enum RecordingFormat: String, CaseIterable, Identifiable {
    case mov = "mov"
    case gif = "gif"

    var id: Self { self }

    var shortTitle: String {
        switch self {
        case .mov: return "MOV"
        case .gif: return "GIF"
        }
    }

    var title: String {
        switch self {
        case .mov: return "MOV"
        case .gif: return "GIF (Auto-Export)".localized
        }
    }
}

enum CaptureQuality: String, CaseIterable {
    case hd1080 = "1080p"     // 1080p Full HD, 12–16 Mbps H.264 High Profile
    case ultra4k = "4k"       // 4K Ultra HD (default), true 2x Retina cap 3840×2160, 24–35 Mbps

    var tier: RecordingQualityTier {
        switch self {
        case .hd1080: return .hd1080
        case .ultra4k: return .ultra4k
        }
    }

    var title: String {
        switch self {
        case .ultra4k: return "4K Ultra HD".localized
        case .hd1080: return "1080p Full HD".localized
        }
    }

    var displayName: String {
        switch self {
        case .ultra4k: return "4K".localized
        case .hd1080: return "1080p".localized
        }
    }

    var description: String {
        switch self {
        case .ultra4k: return "True 2x Retina 4K · 24–35 Mbps".localized
        case .hd1080: return "1080p Full HD · 12–16 Mbps".localized
        }
    }

    /// Legacy screenshot scaling factor (2x native Retina for 4K, 1x for 1080p).
    var scaleFactor: CGFloat {
        switch self {
        case .ultra4k: return 2.0
        case .hd1080: return 1.0
        }
    }

    var isUltra4k: Bool { self == .ultra4k }

    /// Migrates legacy "efficiency"/"highQuality" saved values into v2.1 tiers.
    static func restored(from raw: String?) -> CaptureQuality? {
        guard let raw else { return nil }
        if let direct = CaptureQuality(rawValue: raw) { return direct }
        switch raw.lowercased() {
        case "highquality", "high", "retina": return .ultra4k
        case "efficiency", "low", "standard": return .hd1080
        default: return nil
        }
    }
}

// MARK: - App Shortcuts (KeyboardShortcuts bridge)

extension AppShortcut {
    var name: KeyboardShortcuts.Name {
        KeyboardShortcuts.Name(rawValue, initial: defaultShortcut)
    }

    private var defaultKey: KeyboardShortcuts.Key {
        switch defaultCombo.key {
        case "1": return .one
        case "2": return .two
        case "4": return .four
        case "5": return .five
        case "q": return .q
        case "l": return .l
        default: return .one
        }
    }

    var defaultShortcut: KeyboardShortcuts.Shortcut {
        var modifiers: NSEvent.ModifierFlags = []
        if defaultCombo.modifiers.contains(.command) { modifiers.insert(.command) }
        if defaultCombo.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if defaultCombo.modifiers.contains(.control) { modifiers.insert(.control) }
        if defaultCombo.modifiers.contains(.option) { modifiers.insert(.option) }
        return .init(defaultKey, modifiers: modifiers)
    }

    var title: String { titleKey.localized }

    var shortcutText: String {
        KeyboardShortcuts.getShortcut(for: name)?.description ?? "—"
    }

    var hint: String {
        KeyboardShortcuts.getShortcut(for: name) == nil ? title : title + " · " + shortcutText
    }

    var usesDefaultShortcut: Bool {
        KeyboardShortcuts.getShortcut(for: name) == defaultShortcut
    }
}

@available(macOS 12.3, *)
@MainActor
final class ShortcutsManager: ObservableObject {
    static let shared = ShortcutsManager()

    @Published private(set) var shortcutBindings: [AppShortcut: KeyboardShortcuts.Shortcut] = [:]
    @Published private(set) var shortcutConflicts: [AppShortcut: [ShortcutConflictKind]] = [:]
    @Published private(set) var registrationStatuses: [AppShortcut: OSStatus] = [:]

    @Published var currentPrefix: String = "bug" {
        didSet {
            UserDefaults.standard.set(currentPrefix, forKey: "currentPrefix")
        }
    }
    @Published var captureQuality: CaptureQuality = .ultra4k {
        didSet {
            UserDefaults.standard.set(captureQuality.rawValue, forKey: "captureQuality")
            if !isRestoringPreferences && captureQuality != oldValue { showQualityFeedback() }
        }
    }
    @Published var recordingFormat: RecordingFormat = .mov {
        didSet {
            UserDefaults.standard.set(recordingFormat.rawValue, forKey: "recordingFormat")
        }
    }

    private var feedbackWindow: NSWindow?
    private var feedbackTask: Task<Void, Never>?
    private var isRestoringPreferences = true

    private init() {
        if let savedMode = UserDefaults.standard.string(forKey: "captureQuality"),
           let mode = CaptureQuality.restored(from: savedMode) {
            captureQuality = mode
        }
        
        // Load saved prefix
        if let savedPrefix = UserDefaults.standard.string(forKey: "currentPrefix") {
            currentPrefix = savedPrefix
        }
        if let savedFormat = UserDefaults.standard.string(forKey: "recordingFormat"),
           let format = RecordingFormat(rawValue: savedFormat) {
            recordingFormat = format
        }
        setupDefaultShortcuts()
        probeAllGlobalHotkeys()
        refreshShortcutBindings()
        setupShortcuts()
        isRestoringPreferences = false
    }

    private func setupDefaultShortcuts() {
        // Name supplies initial defaults while preserving the library's explicit disabled value.
        for action in AppShortcut.allCases { _ = action.name }
        let migrationKey = "qualityShortcutSafetyMigrationV1"
        if !UserDefaults.standard.bool(forKey: migrationKey) {
            if KeyboardShortcuts.getShortcut(for: AppShortcut.toggleQuality.name) == .init(.q, modifiers: [.command, .shift]) {
                KeyboardShortcuts.setShortcut(AppShortcut.toggleQuality.defaultShortcut, for: AppShortcut.toggleQuality.name)
            }
            UserDefaults.standard.set(true, forKey: migrationKey)
        }
    }

    private func refreshShortcutBindings() {
        shortcutBindings = Dictionary(uniqueKeysWithValues: AppShortcut.allCases.compactMap { action in
            KeyboardShortcuts.getShortcut(for: action.name).map { (action, $0) }
        })
        refreshShortcutConflicts()
    }

    private func refreshShortcutConflicts() {
        let symbolicHotKeys = ShortcutConflictDetector.enabledSymbolicHotKeys()
        var updated: [AppShortcut: [ShortcutConflictKind]] = [:]
        for action in AppShortcut.allCases {
            guard let shortcut = shortcutBindings[action] else { continue }
            let combo = ShortcutKeyCombo(
                keyCode: UInt32(shortcut.carbonKeyCode),
                modifiers: ShortcutKeyCombo.modifiers(fromCarbon: UInt32(shortcut.carbonModifiers))
            )
            let status = registrationStatuses[action] ?? noErr
            let found = ShortcutConflictDetector.conflicts(
                for: combo,
                registrationStatus: status,
                enabledSymbolicHotKeys: symbolicHotKeys
            )
            if !found.isEmpty {
                updated[action] = found
            }
        }
        shortcutConflicts = updated
    }

    /// Probes whether another process holds each global capture hotkey using Carbon's
    /// `RegisterEventHotKey` API and immediately unregisters the temporary probe ref.
    private func probeAllGlobalHotkeys(pauseRegisteredHandlers: Bool = false) {
        let globalActions: [AppShortcut] = [.captureScreenshot, .captureZone, .captureGIF]
        var statuses: [AppShortcut: OSStatus] = [:]
        for (index, action) in globalActions.enumerated() {
            guard let shortcut = KeyboardShortcuts.getShortcut(for: action.name) else {
                statuses[action] = noErr
                continue
            }
            if pauseRegisteredHandlers {
                KeyboardShortcuts.disable(action.name)
            }
            var hotKeyRef: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: OSType(0x58475350), id: UInt32(index + 1))
            let status = RegisterEventHotKey(
                UInt32(shortcut.carbonKeyCode),
                UInt32(shortcut.carbonModifiers),
                hotKeyID,
                GetEventDispatcherTarget(),
                0,
                &hotKeyRef
            )
            if status == noErr, let hotKeyRef {
                UnregisterEventHotKey(hotKeyRef)
            }
            if pauseRegisteredHandlers {
                KeyboardShortcuts.enable(action.name)
            }
            statuses[action] = status
        }
        registrationStatuses = statuses
    }

    func conflicts(for action: AppShortcut) -> [ShortcutConflictKind] {
        shortcutConflicts[action] ?? []
    }

    func isShortcutInUse(_ shortcut: KeyboardShortcuts.Shortcut, for action: AppShortcut) -> Bool {
        shortcutBindings.contains { $0.key != action && $0.value == shortcut }
    }

    func shortcutDidChange() {
        probeAllGlobalHotkeys(pauseRegisteredHandlers: true)
        refreshShortcutBindings()
    }

    /// Live glyph string for the currently saved binding (nil when disabled).
    /// Touching `shortcutBindings` keeps SwiftUI hover hints reactive.
    func liveShortcutGlyphs(for action: AppShortcut) -> String? {
        _ = shortcutBindings
        return KeyboardShortcuts.getShortcut(for: action.name)?.description
    }

    func shortcutTooltip(for action: AppShortcut, customizeHint: Bool = false) -> String {
        ShortcutTooltipFormatter.tooltip(
            title: action.title,
            shortcut: liveShortcutGlyphs(for: action),
            customizeHint: customizeHint
        )
    }

    func restoreDefaultShortcuts() {
        KeyboardShortcuts.reset(AppShortcut.allCases.map(\.name))
        probeAllGlobalHotkeys(pauseRegisteredHandlers: true)
        refreshShortcutBindings()
    }

    private func setupShortcuts() {
        // Record MOV: Cmd+Shift+4
        KeyboardShortcuts.onKeyUp(for: AppShortcut.captureZone.name) { [weak self] in
            self?.handleCaptureZone()
        }

        // Record GIF: Cmd+Shift+5
        KeyboardShortcuts.onKeyUp(for: AppShortcut.captureGIF.name) { [weak self] in
            self?.handleCaptureGIF()
        }

        // Capture Screenshot: Cmd+Shift+2
        KeyboardShortcuts.onKeyUp(for: AppShortcut.captureScreenshot.name) { [weak self] in
            self?.handleCaptureScreenshot()
        }

        // Toggle Quality: Control+Shift+Q
        KeyboardShortcuts.onKeyUp(for: AppShortcut.toggleQuality.name) { [weak self] in
            self?.toggleQuality()
        }

        // Change Prefix: Cmd+Shift+L
        KeyboardShortcuts.onKeyUp(for: AppShortcut.changePrefix.name) { [weak self] in
            self?.showSaveDestinationEditor()
        }
    }

    private func handleCaptureZone() {
        handleRecordingShortcut(format: .mov)
    }

    private func handleCaptureGIF() {
        handleRecordingShortcut(format: .gif)
    }

    private func handleRecordingShortcut(format: RecordingFormat) {
        let overlay = OverlayManager.shared
        switch overlay.session.recordingShortcutAction() {
        case .startSelection:
            SettingsPresentation.shared.isPresented = false
            recordingFormat = format
            overlay.showSelectionOverlay()
        case .stopActiveRecording:
            Task { await overlay.stopRecording() }
        case .ignoreBusy:
            return
        }
    }

    private func handleCaptureScreenshot() {
        guard !OverlayManager.shared.isBusy else { return }
        SettingsPresentation.shared.isPresented = false
        OverlayManager.shared.showScreenshotOverlay()
    }

    func toggleQuality() {
        captureQuality = (captureQuality == .ultra4k) ? .hd1080 : .ultra4k
    }



    private func showQualityFeedback() {
        // Ensure we're on the main thread
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.showQualityFeedback()
            }
            return
        }

        // Cancel pending hide task
        feedbackTask?.cancel()

        // Create window if needed
        if feedbackWindow == nil {
            createFeedbackWindow()
        }

        guard let window = feedbackWindow,
              let hostingView = window.contentView as? NSHostingView<QualityFeedbackView> else {
            return
        }

        // Update content
        hostingView.rootView = QualityFeedbackView(mode: captureQuality)
        window.setContentSize(hostingView.fittingSize)
        window.center()
        
        // Ensure window is visible
        window.alphaValue = 1.0
        window.orderFront(nil)

        // Schedule auto-hide
        feedbackTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            
            guard !Task.isCancelled else { return }
            
            await MainActor.run {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    self.feedbackWindow?.animator().alphaValue = 0
                } completionHandler: {
                    Task { @MainActor in
                        self.feedbackWindow?.orderOut(nil)
                    }
                }
            }
        }
    }

    private func createFeedbackWindow() {
        let screenFrame = NSScreen.main?.frame ?? .zero
        let window = NSWindow(
            contentRect: NSRect(x: screenFrame.midX - 220, y: screenFrame.midY, width: 440, height: 1),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        window.level = .floating
        window.backgroundColor = .clear
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let hostingView = NSHostingView(rootView: QualityFeedbackView(mode: captureQuality))
        window.contentView = hostingView
        window.setContentSize(hostingView.fittingSize)
        window.center()
        
        feedbackWindow = window
    }
    
    func showSaveDestinationEditor() {
        SettingsPresentation.shared.show(.saving)
    }
}

// MARK: - Quality Feedback View

struct QualityFeedbackView: View {
    let mode: CaptureQuality
    @ObservedObject private var localizationManager = LocalizationManager.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: mode == .ultra4k ? "sparkles" : "rectangle.inset.filled")
                .font(.system(size: 20, weight: .medium))
                .foregroundColor(mode == .ultra4k ? .yellow : .cyan)

            VStack(alignment: .leading, spacing: 2) {
                Text(mode.title)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(AppShortcut.toggleQuality.hint)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                if AppShortcut.toggleQuality.usesDefaultShortcut {
                    Text("Q = Quality · 4K ↔ 1080p".localized)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(GlassView(material: .hudWindow, blendingMode: .withinWindow))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(mode == .ultra4k ? Color.yellow.opacity(0.3) : Color.cyan.opacity(0.3), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 10, x: 0, y: 5)
        .padding(8)
        .frame(width: 440)
    }
}
