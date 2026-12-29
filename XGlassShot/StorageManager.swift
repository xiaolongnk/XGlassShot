//
//  StorageManager.swift
//  GlassCap
//
//  Handles file storage settings and auto-save logic
//

import Foundation
import SwiftUI
import AppKit
import AudioToolbox
import UniformTypeIdentifiers
import Combine
import AVFoundation

@available(macOS 12.3, *)
@MainActor
final class StorageManager: ObservableObject {

    static let shared = StorageManager()

    // MARK: - Persisted Settings

    @AppStorage("defaultSaveDirectory") private var savedDirectory: String = ""
    @AppStorage("alwaysAskWhereToSave") var alwaysAskWhereToSave: Bool = false
    @AppStorage("lastCaptureURL") private var lastCaptureURLString: String = ""
    @AppStorage("playCaptureSound") var playCaptureSound: Bool = true
    @AppStorage("addScreenshotOutline") var addScreenshotOutline: Bool = false

    // MARK: - Published Properties

    @Published var lastCaptureURL: URL?
    @Published var lastCaptureThumbnail: NSImage?
    @Published private(set) var isLoadingThumbnail = false
    private var lastCaptureAccess: URL?
    private var directoryAccess: URL?

    // MARK: - Computed Properties

    var defaultSaveDirectory: URL {
        get {
            if savedDirectory.isEmpty {
                return defaultPicturesDirectory
            }
            // Always try to use the saved directory even if we can't confirm writability (sandbox limitations)
            return URL(fileURLWithPath: savedDirectory)
        }
        set {
            savedDirectory = newValue.path
            objectWillChange.send()
        }
    }

    private var defaultPicturesDirectory: URL {
        FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures")
    }

    // MARK: - Initialization

    private init() {
        // Restore directory/file grants before attempting to read a preview.
        _ = resolveBookmarkedDirectory()
        if let bookmark = UserDefaults.standard.data(forKey: "lastCaptureBookmark") {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale),
               url.startAccessingSecurityScopedResource() { lastCaptureAccess = url }
        }
        if !lastCaptureURLString.isEmpty {
            let url = lastCaptureAccess ?? URL(fileURLWithPath: lastCaptureURLString)
            lastCaptureURL = url
            loadThumbnail(for: url)
        }
        ClipboardRegisterManager.shared.prepare(latestURL: lastCaptureURL, bookmark: UserDefaults.standard.data(forKey: "lastCaptureBookmark"))
        ClipboardRegisterManager.shared.refresh(in: defaultSaveDirectory)
    }

    // MARK: - Directory Management

    func isDirectoryWritable(_ url: URL) -> Bool {
        FileManager.default.isWritableFile(atPath: url.path)
    }

    func selectSaveDirectory(presenting window: NSWindow? = nil) async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.message = "choose_save_location".localized
        panel.prompt = "select".localized
        panel.directoryURL = defaultSaveDirectory

        let response: NSApplication.ModalResponse
        if let window {
            response = await panel.beginSheetModal(for: window)
        } else {
            response = await panel.begin()
        }

        if response == .OK, let url = panel.url {
            do {
                let bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
                _ = url.startAccessingSecurityScopedResource()
                directoryAccess?.stopAccessingSecurityScopedResource()
                directoryAccess = url
                UserDefaults.standard.set(bookmark, forKey: "saveDirectoryBookmark")
                defaultSaveDirectory = url
                ClipboardRegisterManager.shared.refresh(in: url)
                return url
            } catch {
                // Keep the previous working destination if the new grant cannot be persisted.
                NSAlert(error: error).runModal()
                return nil
            }
        }
        return nil
    }

    func resolveBookmarkedDirectory() -> URL? {
        if let directoryAccess { return directoryAccess }
        guard let bookmarkData = UserDefaults.standard.data(forKey: "saveDirectoryBookmark") else {
            return nil
        }

        do {
            var isStale = false
            let url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )

            if isStale {
                // Recreate bookmark
                let newBookmarkData = try url.bookmarkData(
                    options: .withSecurityScope,
                    includingResourceValuesForKeys: nil,
                    relativeTo: nil
                )
                UserDefaults.standard.set(newBookmarkData, forKey: "saveDirectoryBookmark")
            }

            _ = url.startAccessingSecurityScopedResource()
            directoryAccess = url
            defaultSaveDirectory = url
            return url
        } catch {
            print("Failed to resolve bookmark: \(error)")
            return nil
        }
    }

    // MARK: - File Naming

    func generateScreenshotFilename(prefix: String = "") -> String {
        CaptureFileStore.filename(prefix: prefix, extension: "png")
    }

    func generateRecordingFilename(prefix: String = "") -> String {
        CaptureFileStore.filename(prefix: prefix, extension: "mov")
    }

    func generateGIFFilename(prefix: String = "") -> String {
        CaptureFileStore.filename(prefix: prefix, extension: "gif")
    }

    @AppStorage("pendingRecordingPath") private var pendingRecordingPath = ""
    var pendingRecordingURL: URL? {
        guard !pendingRecordingPath.isEmpty,
              FileManager.default.fileExists(atPath: pendingRecordingPath) else { return nil }
        return URL(fileURLWithPath: pendingRecordingPath)
    }

    func recoveryDirectory() throws -> URL {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = support.appendingPathComponent("GlassCap/Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func makeRecoveryRecordingURL() throws -> URL {
        let directory = try recoveryDirectory()
        let filename = CaptureFileStore.availableFilename(prefix: "", extension: "mov", in: directory)
        let url = directory.appendingPathComponent(filename)
        pendingRecordingPath = url.path
        return url
    }

    private func recordingSaved(from source: URL) {
        // Never remove the recovery source until the destination copy has succeeded.
        do {
            try FileManager.default.removeItem(at: source)
            if pendingRecordingPath == source.path { pendingRecordingPath = "" }
        } catch {
            // A redundant recovery copy is preferable to losing a recording.
            NSLog("GlassCap: could not remove saved recovery copy: %@", error.localizedDescription)
        }
    }

    // MARK: - Save Operations
    
    private func getTargetDirectory() -> (url: URL, releaseAccess: Bool)? {
        if alwaysAskWhereToSave { return nil }
        
        // If no custom directory set, use default Pictures
        if savedDirectory.isEmpty {
            return (defaultPicturesDirectory, false)
        }
        
        // Try to resolve bookmark for custom directory
        if let url = resolveBookmarkedDirectory() {
            return (url, false)
        }
        
        // Fallback: This is likely to fail in sandbox if bookmark is missing/invalid
        // But we return it anyway to attempt write or let it fail
        return (URL(fileURLWithPath: savedDirectory), false) 
    }

    /// Save screenshot data to default directory or prompt user
    /// Returns the URL where the file was saved
    func saveScreenshot(data: Data, prefix: String = "") async throws -> URL {
        let baseFilename = generateScreenshotFilename(prefix: prefix)

        // Try silent save first if configured
        // We now optimistically try to save to the default directory.
        // If it fails (e.g., sandbox issue without bookmark), we catch the error and fall back to the panel.
        if let (directory, releaseAccess) = getTargetDirectory() {
            defer {
                if releaseAccess {
                    directory.stopAccessingSecurityScopedResource()
                }
            }
            
            let filename = CaptureFileStore.availableFilename(prefix: prefix, extension: "png", in: directory)
            let destinationURL = directory.appendingPathComponent(filename)
            
            do {
                try CaptureFileStore.writeScreenshot(data, to: destinationURL)
                
                // Update last capture
                updateLastCapture(url: destinationURL)
                
                // Play capture sound
                playCaptureConfirmation()
                
                return destinationURL
            } catch {
                print("Silent save failed: \(error)")
                // Fallback to panel if silent save fails
            }
        }

        // Fallback or explicit "always ask": Show Panel
        return try await saveWithPanel(data: data, filename: baseFilename, fileType: .png)
    }

    /// Save video file to default directory or prompt user
    /// Returns the URL where the file was saved
    func saveRecording(from tempURL: URL, prefix: String = "") async throws -> URL {
        let baseFilename = generateRecordingFilename(prefix: prefix)

        // Try silent save first if configured
        if let (directory, releaseAccess) = getTargetDirectory() {
            defer {
                if releaseAccess {
                    directory.stopAccessingSecurityScopedResource()
                }
            }
            
            let filename = CaptureFileStore.availableFilename(prefix: prefix, extension: "mov", in: directory)
            let destinationURL = directory.appendingPathComponent(filename)
            
            do {
                try CaptureFileStore.copyRecording(from: tempURL, to: destinationURL)
                recordingSaved(from: tempURL)

                // Update last capture
                updateLastCapture(url: destinationURL)

                // Play capture sound
                playCaptureConfirmation()

                return destinationURL
            } catch {
                print("Silent save recording failed: \(error)")
                // Fallback to panel
            }
        }
        
        // Fallback or explicit "always ask": Show Panel
        return try await saveRecordingWithPanel(from: tempURL, filename: baseFilename)
    }

    /// Save exported GIF file to default directory or prompt user.
    func saveGIF(from stagedURL: URL, prefix: String = "") async throws -> URL {
        let baseFilename = generateGIFFilename(prefix: prefix)

        if let (directory, releaseAccess) = getTargetDirectory() {
            defer {
                if releaseAccess {
                    directory.stopAccessingSecurityScopedResource()
                }
            }

            let filename = CaptureFileStore.availableFilename(prefix: prefix, extension: "gif", in: directory)
            let destinationURL = directory.appendingPathComponent(filename)
            do {
                try CaptureFileStore.writeGIF(from: stagedURL, to: destinationURL)
                updateLastCapture(url: destinationURL)
                playCaptureConfirmation()
                return destinationURL
            } catch {
                print("Silent save GIF failed: \(error)")
            }
        }

        let data = try Data(contentsOf: stagedURL, options: .mappedIfSafe)
        return try await saveWithPanel(data: data, filename: baseFilename, fileType: .gif)
    }

    /// Save an exported video (MP4/GIF) from a staged temporary file to the
    /// configured destination, falling back to a save panel when needed.
    func saveExportedVideo(from stagedURL: URL, prefix: String = "", fileExtension: String = "mp4") async throws -> URL {
        let ext = fileExtension.lowercased()
        let isGIF = ext == "gif"
        let baseFilename = CaptureFileStore.filename(prefix: prefix, extension: ext)

        if let (directory, releaseAccess) = getTargetDirectory() {
            defer {
                if releaseAccess {
                    directory.stopAccessingSecurityScopedResource()
                }
            }
            let filename = CaptureFileStore.availableFilename(prefix: prefix, extension: ext, in: directory)
            let destinationURL = directory.appendingPathComponent(filename)
            do {
                try FileManager.default.copyItem(at: stagedURL, to: destinationURL)
                updateLastCapture(url: destinationURL)
                playCaptureConfirmation()
                return destinationURL
            } catch {
                print("Silent save export failed: \(error)")
            }
        }

        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = baseFilename
        savePanel.allowedContentTypes = [isGIF ? .gif : .mpeg4Movie]
        savePanel.canCreateDirectories = true
        savePanel.isExtensionHidden = false
        savePanel.directoryURL = defaultSaveDirectory
        let response = await savePanel.begin()
        guard response == .OK, let destinationURL = savePanel.url else {
            throw StorageError.saveCancelled
        }
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }
        try FileManager.default.copyItem(at: stagedURL, to: destinationURL)
        updateLastCapture(url: destinationURL)
        playCaptureConfirmation()
        return destinationURL
    }

    func cleanupRecoveryRecording(at url: URL) {
        recordingSaved(from: url)
    }

    private func saveWithPanel(data: Data, filename: String, fileType: UTType) async throws -> URL {
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = filename
        savePanel.allowedContentTypes = [fileType]
        savePanel.canCreateDirectories = true
        savePanel.isExtensionHidden = false
        savePanel.directoryURL = defaultSaveDirectory

        let response = await savePanel.begin()

        guard response == .OK, let destinationURL = savePanel.url else {
            throw StorageError.saveCancelled
        }

        try data.write(to: destinationURL, options: .atomic)

        // Update last capture
        updateLastCapture(url: destinationURL)

        // Play capture sound
        playCaptureConfirmation()

        return destinationURL
    }

    private func saveRecordingWithPanel(from tempURL: URL, filename: String) async throws -> URL {
        let savePanel = NSSavePanel()
        savePanel.nameFieldStringValue = filename
        savePanel.allowedContentTypes = [.movie]
        savePanel.canCreateDirectories = true
        savePanel.isExtensionHidden = false
        savePanel.directoryURL = defaultSaveDirectory
        savePanel.title = "save_recording".localized
        savePanel.message = "choose_location".localized

        let response = await savePanel.begin()

        guard response == .OK, let destinationURL = savePanel.url else {
            // The recording stays in the persistent Recovery folder.
            throw StorageError.saveCancelled
        }

        if destinationURL.resolvingSymlinksInPath() == tempURL.resolvingSymlinksInPath() {
            pendingRecordingPath = ""
            updateLastCapture(url: destinationURL)
            playCaptureConfirmation()
            return destinationURL
        }
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try CaptureFileStore.replaceRecording(from: tempURL, to: destinationURL)
        } else {
            try CaptureFileStore.copyRecording(from: tempURL, to: destinationURL)
        }
        recordingSaved(from: tempURL)

        // Update last capture
        updateLastCapture(url: destinationURL)

        // Play capture sound
        playCaptureConfirmation()

        return destinationURL
    }

    // MARK: - Feedback

    func playCaptureConfirmation() {
        guard playCaptureSound else { return }

        // Play a clear sound effect (Tink) for better audibility
        NSSound(named: "Tink")?.play()
    }

    private var flashWindow: NSWindow?
    
    func showVisualFlash(on selectedScreen: NSScreen? = nil) {
        // Ensure we're on the main thread
        guard Thread.isMainThread else {
            DispatchQueue.main.async { [weak self] in
                self?.showVisualFlash(on: selectedScreen)
            }
            return
        }

        guard let screen = selectedScreen ?? NSScreen.main else { return }

        // Create window if needed
        if flashWindow == nil {
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver
            window.backgroundColor = .clear
            window.isOpaque = false // Allow alpha changes
            // Paint the flash on a white content layer so the window itself
            // stays clear for behind-window Liquid Glass translucency.
            let flashSurface = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            flashSurface.wantsLayer = true
            flashSurface.layer?.backgroundColor = NSColor.white.cgColor
            flashSurface.autoresizingMask = [.width, .height]
            window.contentView = flashSurface
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            flashWindow = window
        }

        guard let window = flashWindow else { return }
        
        // Update frame in case screen changed
        window.setFrame(screen.frame, display: true)
        
        // Reset state
        window.alphaValue = 0.3
        window.orderFront(nil)

        // Fade out
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            window.animator().alphaValue = 0
        } completionHandler: {
            window.orderOut(nil)
        }
    }

    // MARK: - Recent Capture

    /// Clears the persisted recent-capture pointer after that capture is moved to Trash.
    func forgetLastCapture(matching url: URL) {
        guard let current = lastCaptureURL,
              CaptureHistory.normalizedURL(current) == CaptureHistory.normalizedURL(url) else { return }
        lastCaptureAccess?.stopAccessingSecurityScopedResource()
        lastCaptureAccess = nil
        lastCaptureURL = nil
        lastCaptureThumbnail = nil
        isLoadingThumbnail = false
        lastCaptureURLString = ""
        UserDefaults.standard.removeObject(forKey: "lastCaptureBookmark")
    }

    /// Reloads the recent capture thumbnail after in-place post-capture annotation edits.
    func reloadLastCaptureThumbnail(matching url: URL) {
        guard let current = lastCaptureURL,
              CaptureHistory.normalizedURL(current) == CaptureHistory.normalizedURL(url) else { return }
        loadThumbnail(for: current)
    }

    private func updateLastCapture(url: URL) {
        lastCaptureAccess?.stopAccessingSecurityScopedResource()
        lastCaptureAccess = nil
        if let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(bookmark, forKey: "lastCaptureBookmark")
            // Keep the preview file readable even after the save directory changes.
            var stale = false
            if let scopedURL = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale),
               scopedURL.startAccessingSecurityScopedResource() { lastCaptureAccess = scopedURL }
        } else { UserDefaults.standard.removeObject(forKey: "lastCaptureBookmark") }
        lastCaptureURL = url
        lastCaptureURLString = url.path
        loadThumbnail(for: url)
        pushToClipboardRegister(url: url)
    }

    private func pushToClipboardRegister(url: URL) {
        let history = ClipboardRegisterManager.shared
        history.showLatest(url: url)
        history.addEntry(imageURL: url)
    }

    private func loadThumbnail(for url: URL) {
        isLoadingThumbnail = true
        lastCaptureThumbnail = nil
        Task {
            let image = await CaptureThumbnail.mediaImage(at: url)
            guard lastCaptureURL == url else { return }
            lastCaptureThumbnail = image.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
            isLoadingThumbnail = false
        }
    }

}
