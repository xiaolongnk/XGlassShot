import Foundation
import AppKit
import SwiftUI
import Combine

@MainActor
final class OverlayManager: ObservableObject {
    static let shared = OverlayManager()
    @Published private(set) var session = CaptureSession()
    @Published var pendingPostAction: CapturePostActionRequest?
    private var statusItem: NSStatusItem?
    private var selectionOverlay: SelectionOverlay?
    private var recordingInterruption: Error?
    private var selectionPreparation: Task<Void, Never>?
    private var activeRecordingFormat: RecordingFormat = .mov

    var isShowingOverlay: Bool {
        if case .selecting = session.phase { return true }
        return false
    }
    var isRecording: Bool { session.phase == .recording }
    var isBusy: Bool { session.phase != .idle }

    private init() {
        selectionOverlay = SelectionOverlay()
        ScreenRecorder.shared.onRecordingError = { [weak self] error in
            guard let self else { return }
            if self.session.phase == .processing(.recording) { self.recordingInterruption = error }
            else { Task { @MainActor in await self.stopRecording(interruption: error) } }
        }
    }

    func setSelectionOverlay(_ overlay: SelectionOverlay) { selectionOverlay = overlay }
    func ensureSelectionOverlayReady() {
        if selectionOverlay == nil { selectionOverlay = SelectionOverlay() }
    }
    func showSelectionOverlay() { beginSelection(.recording) }
    func showScreenshotOverlay(on screen: NSScreen? = nil, postAction: CapturePostAction = .none, delaySeconds: Int = 0) {
        beginSelection(.screenshot(postAction), on: screen, delaySeconds: delaySeconds)
    }

    private func beginSelection(_ intent: CaptureIntent, on screen: NSScreen? = nil, delaySeconds: Int = 0) {
        guard NSApp.modalWindow == nil, session.begin(intent) else { return }
        recordingInterruption = nil
        selectionPreparation = Task { @MainActor in
            defer { if !Task.isCancelled { selectionPreparation = nil } }
            do {
                if delaySeconds > 0 { try await Task.sleep(for: .seconds(delaySeconds)) }
                let content = await PermissionManager.shared.liveCaptureContent()
                try Task.checkCancellation()
                guard let content else {
                    session.cancelSelection()
                    showPermissionAlert()
                    return
                }

                let layout = NSScreen.screens.map(DisplayLayout.init)
                let screens = NSScreen.screens.filter {
                    screen == nil || ($0.displayIdentifier != 0 && $0.displayIdentifier == screen?.displayIdentifier)
                }
                guard !screens.isEmpty else { throw CaptureGeometryError.displayUnavailable }
                var snapshots: [UInt32: CGImage] = [:]
                if case .screenshot = intent {
                    snapshots = try await ScreenRecorder.shared.captureDisplaySnapshots(screens: screens, content: content)
                    try Task.checkCancellation()
                    guard layout == NSScreen.screens.map(DisplayLayout.init) else {
                        throw CaptureGeometryError.displayUnavailable
                    }
                }
                showSelection(screens: screens, snapshots: snapshots)
            } catch {
                guard !Task.isCancelled else { return }
                session.cancelSelection()
                reportFailure(error)
            }
        }
    }

    private func showSelection(screens: [NSScreen], snapshots: [UInt32: CGImage]) {
        ensureSelectionOverlayReady()
        guard let overlay = selectionOverlay else { session.cancelSelection(); return }
        overlay.onConfirm = { [weak self] rect, annotations, screen, snapshot in
            self?.captureConfirmed(rect: rect, annotations: annotations, screen: screen, snapshot: snapshot)
        }
        overlay.onCancel = { [weak self] in self?.cancelSelection() }
        overlay.show(screens: screens, snapshots: snapshots)
    }

    func cancelSelection() {
        selectionPreparation?.cancel()
        selectionPreparation = nil
        selectionOverlay?.hide()
        session.cancelSelection()
    }

    private func showPermissionAlert() {
        let alert = NSAlert()
        alert.messageText = "Screen recording permission is required".localized
        alert.informativeText = "Allow XGlassShot in System Settings, then try capturing again.".localized
        alert.addButton(withTitle: "Open Settings".localized)
        alert.addButton(withTitle: "Cancel".localized)
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { PermissionManager.shared.openSystemSettings() }
    }

    private func captureConfirmed(rect: CGRect, annotations: [CaptureAnnotation], screen: NSScreen, snapshot: CGImage?) {
        guard let intent = session.confirm() else { return }
        let quality = ShortcutsManager.shared.captureQuality
        if intent == .recording {
            activeRecordingFormat = ShortcutsManager.shared.recordingFormat
        }
        Task { await finishCapture(intent, rect: rect, annotations: annotations, screen: screen, snapshot: snapshot, quality: quality) }
    }

    private func finishCapture(_ intent: CaptureIntent, rect: CGRect, annotations: [CaptureAnnotation], screen: NSScreen, snapshot: CGImage?, quality: CaptureQuality) async {
        // Keep the operation locked until capture and saving finish.
        do {
            switch intent {
            case .screenshot(let action):
                guard let snapshot else { throw CaptureGeometryError.displayUnavailable }
                let url = try await ScreenRecorder.shared.saveScreenshot(snapshot: snapshot, region: rect, annotations: annotations, screen: screen, quality: quality)
                if action != .none {
                    pendingPostAction = CapturePostActionRequest(action: action, url: url)
                    NSWorkspace.shared.open(Bundle.main.bundleURL)
                    NSApp.activate(ignoringOtherApps: true)
                }
                session.finish()
            case .recording:
                try await Task.sleep(for: .milliseconds(150))
                try await ScreenRecorder.shared.startRecording(region: rect, screen: screen, quality: quality)
                session.recordingStarted()
                showStopButton()
                if let recordingInterruption { await stopRecording(interruption: recordingInterruption) }
            }
        } catch StorageError.saveCancelled {
            session.finish()
        } catch {
            session.finish()
            if PermissionManager.isScreenCapturePermissionDenied(error) {
                PermissionManager.shared.updatePermissionStatus()
                showPermissionAlert()
            } else {
                reportFailure(error, recoveryURL: intent == .recording ? ScreenRecorder.shared.recoveryURL : nil)
            }
        }
    }

    private func showStopButton() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem?.button?.title = "stop_recording".localized
        statusItem?.button?.target = self
        statusItem?.button?.action = #selector(stopButtonClicked)
    }
    @objc private func stopButtonClicked() { Task { await stopRecording() } }

    func stopRecording(interruption: Error? = nil) async {
        guard session.beginStop() else { return }
        defer {
            session.finish()
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
        }
        do {
            let tempURL = try await ScreenRecorder.shared.stopRecording()
            let prefix = ShortcutsManager.shared.currentPrefix
            if activeRecordingFormat == .gif {
                let stagedGIFURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("glasscap-auto-\(UUID().uuidString).gif")
                defer { try? FileManager.default.removeItem(at: stagedGIFURL) }
                let gifOptions = GIFExporter.Options.loadFromDefaults()
                _ = try await GIFExporter.export(from: tempURL, to: stagedGIFURL, options: gifOptions)
                let gifURL = try await StorageManager.shared.saveGIF(from: stagedGIFURL, prefix: prefix)
                StorageManager.shared.cleanupRecoveryRecording(at: tempURL)
                ClipboardRegisterManager.shared.copyImage(at: gifURL)
            } else if GlassCapPreferences.cleanStudioBackdropEnabled() {
                let stagedURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("lumicat-studio-\(UUID().uuidString).mp4")
                defer { try? FileManager.default.removeItem(at: stagedURL) }
                let options = VideoBeautifyOptions(
                    backdrop: GlassCapPreferences.studioBackdrop(),
                    aspect: .original,
                    preset: .master,
                    backdropImageURL: GlassCapPreferences.resolvedStudioBackdropImageURL()
                )
                _ = try await VideoBeautifyExporter.export(input: tempURL, output: stagedURL, options: options)
                let url = try await StorageManager.shared.saveExportedVideo(
                    from: stagedURL,
                    prefix: prefix,
                    fileExtension: "mp4"
                )
                StorageManager.shared.cleanupRecoveryRecording(at: tempURL)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
            } else {
                let url = try await StorageManager.shared.saveRecording(from: tempURL, prefix: prefix)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([url as NSURL])
            }
            if let interruption {
                reportFailure(interruption, detail: "Recording was interrupted. The captured portion was saved.".localized)
            }
        } catch StorageError.saveCancelled {
            reportFailure(StorageError.saveCancelled, recoveryURL: StorageManager.shared.pendingRecordingURL)
        } catch {
            reportFailure(error, recoveryURL: StorageManager.shared.pendingRecordingURL)
        }
    }

    private func reportFailure(_ error: Error, detail: String? = nil, recoveryURL: URL? = nil) {
        let recoveryFile = recoveryURL.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Capture needs attention".localized
        alert.informativeText = detail ?? error.localizedDescription
        if let recoveryURL = recoveryFile {
            alert.informativeText += "\n\n" + "Your recording is kept here:".localized + "\n" + recoveryURL.path
            alert.addButton(withTitle: "Show Recording".localized)
        }
        alert.addButton(withTitle: "OK".localized)
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn, let recoveryURL = recoveryFile {
            NSWorkspace.shared.activateFileViewerSelecting([recoveryURL])
        }
    }
}

private struct DisplayLayout: Equatable {
    let id: UInt32
    let frame: CGRect
    let scale: CGFloat

    init(_ screen: NSScreen) {
        id = screen.displayIdentifier
        frame = screen.frame
        scale = screen.backingScaleFactor
    }
}
