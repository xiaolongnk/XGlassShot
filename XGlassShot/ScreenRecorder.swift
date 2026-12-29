import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreGraphics
import AppKit

@available(macOS 14.6, *)
@MainActor
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    static let shared = ScreenRecorder()
    private var stream: SCStream?
    private let writer = RecordingWriter()
    private var microphoneEngine: MicrophoneCaptureEngine?
    private var recordingURL: URL?
    var recoveryURL: URL? { recordingURL }
    private var starting = false
    private var startFailure: Error?
    var onRecordingError: ((Error) -> Void)?

    func startRecording(region: CGRect, screen: NSScreen, quality: CaptureQuality) async throws {
        guard stream == nil, !starting else { throw ScreenRecorderError.alreadyRecording }
        starting = true
        startFailure = nil
        recordingURL = nil
        defer { starting = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = findDisplay(for: screen, in: content.displays) else {
                throw CaptureGeometryError.displayUnavailable
            }
            let rect = try convertToDisplayCoordinates(region, screen: screen, display: display)
            // True Retina physical pixels: logical points × display backingScaleFactor,
            // capped cleanly at 3840×2160 (4K) or 1920×1080 (1080p).
            let pixelSize = RecordingSpec.targetPixelSize(
                logicalSize: rect.size,
                backingScale: screen.backingScaleFactor,
                tier: quality.tier
            )
            let fps = GlassCapPreferences.recordingFrameRate()
            let captureAudio = GlassCapPreferences.recordsSystemAudio()
            var captureMic = GlassCapPreferences.recordsMicrophone()
            let micNoiseSuppression = GlassCapPreferences.micNoiseSuppressionEnabled()
            if captureMic {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                if !granted { captureMic = false }
            }
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            config.width = max(2, Int(pixelSize.width))
            config.height = max(2, Int(pixelSize.height))
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.showsCursor = !GlassCapPreferences.hidesCursorWhileRecording()
            config.capturesAudio = captureAudio
            if captureAudio {
                config.sampleRate = 48_000
                config.channelCount = 2
                config.excludesCurrentProcessAudio = true
            }
            config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
            config.queueDepth = 5
            let url = try StorageManager.shared.makeRecoveryRecordingURL()
            recordingURL = url
            let bitrate = RecordingSpec.videoBitrate(pixelSize: pixelSize, fps: fps, tier: quality.tier)
            try await writer.prepare(
                url: url,
                videoBitrate: bitrate,
                fps: fps,
                systemAudioEnabled: captureAudio,
                microphoneEnabled: captureMic,
                micNoiseSuppressionEnabled: micNoiseSuppression
            )

            // Primary mic path: Apple AVAudioEngine + voice processing (AI noise
            // suppression + echo cancellation). Falls back to ScreenCaptureKit's
            // microphone stream if the engine/hardware declines voice processing.
            let writerRef = writer
            var micEngine: MicrophoneCaptureEngine?
            var useSCKMicFallback = false
            if captureMic {
                let candidate = MicrophoneCaptureEngine(
                    noiseSuppressionEnabled: micNoiseSuppression,
                    queue: writer.queue
                ) { sample in
                    try? writerRef.appendAudio(sample, source: .microphone)
                }
                do {
                    try candidate.start()
                    micEngine = candidate
                } catch {
                    useSCKMicFallback = true
                }
            }
            if useSCKMicFallback {
                if #available(macOS 15.0, *) {
                    config.captureMicrophone = true
                    config.capturesAudio = true
                    config.sampleRate = 48_000
                    config.channelCount = 2
                    config.excludesCurrentProcessAudio = true
                } else {
                    captureMic = false
                }
            }

            let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: self)
            self.stream = stream
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: writer.queue)
            if captureAudio {
                // System audio is optional: keep recording video if audio cannot attach.
                try? stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: writer.queue)
            }
            if captureMic && useSCKMicFallback {
                if #available(macOS 15.0, *) {
                    try? stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: writer.queue)
                }
            }
            do {
                try await stream.startCapture()
            } catch {
                micEngine?.stop()
                throw error
            }
            if let startFailure {
                micEngine?.stop()
                throw startFailure
            }
            self.microphoneEngine = micEngine
        } catch {
            let failedStream = stream
            stream = nil
            microphoneEngine?.stop()
            microphoneEngine = nil
            if let failedStream { try? await failedStream.stopCapture() }
            await writer.cancel()
            throw error
        }
    }

    func stopRecording() async throws -> URL {
        guard let stream else { throw ScreenRecorderError.notRecording }
        // Clear first: an expected stop callback must not start another finalization.
        self.stream = nil
        microphoneEngine?.stop()
        microphoneEngine = nil
        do { try await stream.stopCapture() }
        catch { /* An interrupted stream can still have a playable partial recording. */ }
        let url = try await writer.finish()
        recordingURL = nil
        return url
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor in
            guard self.stream === stream else { return }
            self.microphoneEngine?.stop()
            self.microphoneEngine = nil
            if self.starting { self.startFailure = error }
            else { self.onRecordingError?(error) }
        }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio {
            do { try writer.appendAudio(sampleBuffer, source: .system) } catch {
                // Audio is best-effort: never abort a video recording over one dropped buffer.
            }
            return
        }
        if #available(macOS 15.0, *), type == .microphone {
            do { try writer.appendAudio(sampleBuffer, source: .microphone) } catch {
                // Microphone is best-effort: never abort a video recording.
            }
            return
        }
        guard type == .screen else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let status = attachments.first?[.status] as? Int,
           SCFrameStatus(rawValue: status) != .complete { return }
        do { try writer.append(sampleBuffer) }
        catch {
            Task { @MainActor in
                guard self.stream === stream else { return }
                if self.starting { self.startFailure = error }
                else { self.onRecordingError?(error) }
            }
        }
    }

    func captureDisplaySnapshots(screens: [NSScreen], content: SCShareableContent) async throws -> [UInt32: CGImage] {
        try await withThrowingTaskGroup(of: (UInt32, CGImage).self) { group in
            for screen in screens {
                guard let display = findDisplay(for: screen, in: content.displays),
                      display.frame.size == screen.frame.size else {
                    throw CaptureGeometryError.displayUnavailable
                }
                let filter = SCContentFilter(display: display, excludingWindows: [])
                filter.includeMenuBar = true
                let config = SCStreamConfiguration()
                let scale = CGFloat(filter.pointPixelScale)
                config.width = Int(ceil(display.frame.width * scale))
                config.height = Int(ceil(display.frame.height * scale))
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = false
                let id = display.displayID
                group.addTask {
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    return (id, image)
                }
            }
            var snapshots: [UInt32: CGImage] = [:]
            for try await (id, image) in group { snapshots[id] = image }
            return snapshots
        }
    }

    func saveScreenshot(snapshot: CGImage, region: CGRect, annotations: [CaptureAnnotation], screen: NSScreen, quality: CaptureQuality) async throws -> URL {
        let pixels = try CaptureGeometry.pixels(
            for: region, displaySize: screen.frame.size,
            imageSize: CGSize(width: snapshot.width, height: snapshot.height)
        )
        let scaleFactor = quality.scaleFactor
        let width = Int(ceil(region.width * scaleFactor))
        let height = Int(ceil(region.height * scaleFactor))
        // Crop in top-left display pixels. Draw the enclosing pixels at the requested
        // output scale, retaining the fractional offset at the selection edges.
        let imageBounds = CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height)
        let enclosingPixels = pixels.integral.intersection(imageBounds)
        guard let cropped = snapshot.cropping(to: enclosingPixels),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: snapshot.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
              ) else { throw ScreenRecorderError.writerSetupFailed }
        let scaleX = CGFloat(width) / pixels.width
        let scaleY = CGFloat(height) / pixels.height
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(
            x: (enclosingPixels.minX - pixels.minX) * scaleX,
            y: (pixels.maxY - enclosingPixels.maxY) * scaleY,
            width: enclosingPixels.width * scaleX, height: enclosingPixels.height * scaleY
        ))
        guard let image = context.makeImage() else { throw ScreenRecorderError.writerSetupFailed }

        // Apply outline if configured
        var finalImage = image
        if StorageManager.shared.addScreenshotOutline {
            if let outlinedImage = applyOutline(to: image) {
                finalImage = outlinedImage
            }
        }
        
        // Burn annotations into the final image with the pure CoreGraphics renderer
        if !annotations.isEmpty {
            finalImage = CaptureAnnotationRenderer.render(
                annotations: annotations,
                onto: finalImage,
                scaleFactor: scaleFactor
            )
        }

        // Convert to PNG data first (deep copy/serialization)
        let bitmapRep = NSBitmapImageRep(cgImage: finalImage)
        guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
            throw ScreenRecorderError.writerSetupFailed
        }

        // Copy to clipboard using the clean data-backed NSImage
        if let clipboardImage = NSImage(data: pngData) {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([clipboardImage])
        }

        // Use StorageManager for silent auto-save
        let prefix = ShortcutsManager.shared.currentPrefix
        let destinationURL = try await StorageManager.shared.saveScreenshot(data: pngData, prefix: prefix)

        // Show visual flash feedback
        StorageManager.shared.showVisualFlash(on: screen)

        return destinationURL
    }

    // MARK: - Display Matching

    /// Find the SCDisplay that matches the given NSScreen
    private func findDisplay(for screen: NSScreen, in displays: [SCDisplay]) -> SCDisplay? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let id = try? CaptureGeometry.displayID(expected: number.uint32Value, available: displays.map(\.displayID)) else { return nil }
        return displays.first { $0.displayID == id }
    }

    private func convertToDisplayCoordinates(_ region: CGRect, screen: NSScreen, display: SCDisplay) throws -> CGRect {
        try CaptureGeometry.region(region, in: CGRect(origin: .zero, size: display.frame.size))
    }

    /// Applies a 1px inner border to the image
    private func applyOutline(to cgImage: CGImage) -> CGImage? {
        let width = cgImage.width
        let height = cgImage.height
        let rect = CGRect(x: 0, y: 0, width: width, height: height)

        // Create context
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
        
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        ) else {
            return nil
        }

        // Draw original image
        context.draw(cgImage, in: rect)

        // Draw basic 1px border
        // We stroke the rect. Since stroke is centered on the line, we inset by 0.5 to keep it inside.
        let borderPath = CGPath(rect: rect.insetBy(dx: 0.5, dy: 0.5), transform: nil)
        
        // Inner shadow/border (white) for visibility on dark backgrounds
        context.setStrokeColor(red: 1, green: 1, blue: 1, alpha: 0.2)
        context.setLineWidth(1)
        context.addPath(borderPath)
        context.strokePath()

        // Main border (black)
        context.setStrokeColor(red: 0, green: 0, blue: 0, alpha: 0.15)
        context.setLineWidth(1)
        context.addPath(borderPath)
        context.strokePath()

        return context.makeImage()
    }

}

enum ScreenRecorderError: LocalizedError {
    case alreadyRecording
    case writerSetupFailed
    case notRecording
    case writerNotAvailable
    case noRecordingURL
    case saveCancelled
    case noFramesCaptured

    var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            return "Recording is already in progress"
        case .writerSetupFailed:
            return "Failed to setup video writer"
        case .notRecording:
            return "No recording in progress"
        case .writerNotAvailable:
            return "Video writer is not available"
        case .noRecordingURL:
            return "Recording URL is not available"
        case .saveCancelled:
            return "Save was cancelled"
        case .noFramesCaptured:
            return "No frames were captured during recording"
        }
    }
}
