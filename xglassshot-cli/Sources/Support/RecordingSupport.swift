import AppKit
import AVFoundation
import Foundation
import ScreenCaptureKit

// MARK: - Shared capture target resolution

enum CaptureTargetError: LocalizedError {
    case invalidRegion(String)
    case noScreens
    case screenOutOfRange(Int, Int)
    case windowUnavailable(Int)
    case displayUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidRegion(let message): return message
        case .noScreens: return "No screens found."
        case .screenOutOfRange(let index, let count):
            return "Screen index \(index) is out of range. Use `xglassshot screens` to list displays (0..<\(count))."
        case .windowUnavailable(let id):
            return "Window \(id) is no longer available for capture. It may have closed or been minimized."
        case .displayUnavailable:
            return "The selected display is unavailable."
        }
    }
}

enum CaptureTargetBuilder {
    /// Finds the display hosting a window and returns its display-local padded region.
    static func placement(for window: WindowRecord, padding: CGFloat) throws -> (screenIndex: Int, region: CGRect) {
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else {
            throw CaptureTargetError.noScreens
        }
        let windowRect = window.bounds
        var bestIndex = 0
        var bestGlobal = CGRect.zero
        var bestArea: CGFloat = -1
        for (index, screen) in screens.enumerated() {
            let frame = screen.frame
            let global = CGRect(x: frame.minX, y: primaryHeight - frame.maxY,
                                width: frame.width, height: frame.height)
            let overlap = global.intersection(windowRect)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            if area > bestArea {
                bestArea = area
                bestIndex = index
                bestGlobal = global
            }
        }
        let local = CaptureGeometry.localRegion(window: windowRect, screenGlobal: bestGlobal, padding: padding)
        guard !local.isNull, local.width >= 1, local.height >= 1 else {
            throw CaptureTargetError.invalidRegion("The padded window region is outside every display.")
        }
        let x = max(0, Int(local.minX.rounded(.down)))
        let y = max(0, Int(local.minY.rounded(.down)))
        let right = min(Int(bestGlobal.width), Int(local.maxX.rounded(.up)))
        let bottom = min(Int(bestGlobal.height), Int(local.maxY.rounded(.up)))
        guard right > x, bottom > y else {
            throw CaptureTargetError.invalidRegion("The padded window region is empty.")
        }
        return (bestIndex, CGRect(x: x, y: y, width: right - x, height: bottom - y))
    }

    static func regionString(_ rect: CGRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
    }

    static func parseRegion(_ str: String, screen: NSScreen) throws -> CGRect {
        let parts = str.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4,
              let x = Int(parts[0]), let y = Int(parts[1]),
              let w = Int(parts[2]), let h = Int(parts[3]),
              w > 0, h > 0 else {
            throw CaptureTargetError.invalidRegion("Invalid region. Expected x,y,w,h with positive dimensions.")
        }
        let bounds = CGRect(origin: .zero, size: screen.frame.size)
        let rect = CGRect(x: x, y: y, width: w, height: h)
        guard bounds.contains(rect) else {
            throw CaptureTargetError.invalidRegion("Capture region is outside the selected display. No capture was made.")
        }
        return rect
    }

    static func captureScale(for quality: PixelQuality, logicalSize: CGSize) -> CGFloat {
        switch quality {
        case .low: return 1.0
        case .high: return 2.0
        case .ultra4k:
            let longEdge = max(logicalSize.width, logicalSize.height)
            guard longEdge > 0 else { return 2.0 }
            return BeautifyLayout.target4KLongEdge / longEdge
        }
    }

    private static func findDisplay(for screen: NSScreen, in displays: [SCDisplay]) -> SCDisplay? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return displays.first(where: { $0.displayID == num.uint32Value })
    }

    /// Builds the ScreenCaptureKit filter and configuration for a recording.
    /// Supports cursor-free capture, system audio and custom frame rate.
    @available(macOS 14.0, *)
    static func buildFilterAndConfig(
        screen: Int,
        region: String?,
        windowId: Int?,
        quality: PixelQuality,
        noCursor: Bool,
        audio: Bool,
        fps: Int
    ) async throws -> (filter: SCContentFilter, config: SCStreamConfiguration) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let filter: SCContentFilter
        let config = SCStreamConfiguration()

        if let windowId {
            guard let targetWindow = content.windows.first(where: { $0.windowID == CGWindowID(windowId) }) else {
                throw CaptureTargetError.windowUnavailable(windowId)
            }
            let frame = targetWindow.frame
            let scaleFactor = min(2.0, captureScale(for: quality, logicalSize: frame.size))
            filter = SCContentFilter(desktopIndependentWindow: targetWindow)
            config.width = max(1, Int((frame.width * scaleFactor).rounded()))
            config.height = max(1, Int((frame.height * scaleFactor).rounded()))
        } else {
            let nsScreens = NSScreen.screens
            guard screen >= 0 && screen < nsScreens.count else {
                throw CaptureTargetError.screenOutOfRange(screen, nsScreens.count)
            }
            let nsScreen = nsScreens[screen]
            let captureRegion = try region.map { try parseRegion($0, screen: nsScreen) }
                ?? CGRect(origin: .zero, size: nsScreen.frame.size)
            let scaleFactor = captureScale(for: quality, logicalSize: captureRegion.size)
            guard let targetDisplay = findDisplay(for: nsScreen, in: content.displays) else {
                throw CaptureTargetError.displayUnavailable
            }
            let displayBounds = CGRect(origin: .zero, size: targetDisplay.frame.size)
            guard captureRegion.origin.x.isFinite, captureRegion.origin.y.isFinite,
                  captureRegion.width >= 1, captureRegion.height >= 1,
                  displayBounds.contains(captureRegion) else {
                throw CaptureTargetError.invalidRegion("Capture region is outside the selected display. No capture was made.")
            }
            filter = SCContentFilter(display: targetDisplay, excludingWindows: [])
            config.sourceRect = captureRegion
            config.width = max(1, Int(ceil(captureRegion.width * scaleFactor)))
            config.height = max(1, Int(ceil(captureRegion.height * scaleFactor)))
        }

        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = !noCursor
        config.capturesAudio = audio
        if audio {
            config.sampleRate = 48_000
            config.channelCount = 2
            config.excludesCurrentProcessAudio = true
        }
        let normalizedFPS = VideoBeautifyMath.normalizedFPS(fps)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(normalizedFPS))
        config.queueDepth = 5
        return (filter, config)
    }
}

// MARK: - ScreenCaptureKit recording session

/// Headless ScreenCaptureKit recording session writing H.264 MP4/MOV with
/// optional system audio and faststart optimization. Pure Apple frameworks.
@available(macOS 14.0, *)
final class ScreenCaptureSession: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let writerQueue = DispatchQueue(label: "com.lumicat.recording.writer")
    var stream: SCStream?
    var onError: ((Error) -> Void)?
    private(set) var recordedDuration: TimeInterval = 0

    private let outputURL: URL
    private let quality: PixelQuality
    private let fps: Int
    private let audioEnabled: Bool
    private let fileType: AVFileType

    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var writerConfigured = false
    private var audioConfigured = false
    private var isRecording = true
    private var sessionStartTime: CMTime?
    private var lastVideoTime: CMTime?
    private var finished = false

    init(outputURL: URL, quality: PixelQuality, fps: Int, audioEnabled: Bool) throws {
        self.outputURL = outputURL
        self.quality = quality
        self.fps = VideoBeautifyMath.normalizedFPS(fps)
        self.audioEnabled = audioEnabled
        self.fileType = outputURL.pathExtension.lowercased() == "mp4" ? .mp4 : .mov
        super.init()
        do {
            let writer = try AVAssetWriter(outputURL: outputURL, fileType: fileType)
            writer.shouldOptimizeForNetworkUse = true
            assetWriter = writer
        } catch {
            throw error
        }
    }

    /// Attaches both screen and (optionally) audio outputs and starts capture.
    func start(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws {
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        self.stream = stream
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: writerQueue)
        if audioEnabled {
            // Audio is best-effort: never fail a video recording if audio cannot attach.
            try? stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: writerQueue)
        }
        try await stream.startCapture()
    }

    /// Stops capture, finalizes the file off-main, and returns when complete.
    func stopAndFinish() async {
        isRecording = false
        if let stream {
            try? await stream.stopCapture()
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writerQueue.async { [weak self] in
                guard let self, !self.finished, let writer = self.assetWriter else {
                    continuation.resume()
                    return
                }
                self.finished = true
                guard writer.status == .writing else {
                    if writer.status == .unknown { writer.cancelWriting() }
                    continuation.resume()
                    return
                }
                self.videoInput?.markAsFinished()
                self.audioInput?.markAsFinished()
                writer.finishWriting {
                    self.writerQueue.async {
                        continuation.resume()
                    }
                }
            }
        }
    }

    /// Cancels an unfinished recording and removes the partial file.
    func cancel() {
        isRecording = false
        if let stream { Task { try? await stream.stopCapture() } }
        writerQueue.async { [weak self] in
            guard let self, let writer = self.assetWriter else { return }
            self.finished = true
            if writer.status == .writing || writer.status == .unknown {
                writer.cancelWriting()
            }
            try? FileManager.default.removeItem(at: self.outputURL)
        }
    }

    // MARK: SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        isRecording = false
        onError?(error)
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard isRecording else { return }
        switch type {
        case .screen:
            handleVideo(sampleBuffer)
        case .audio:
            handleAudio(sampleBuffer)
        default:
            break
        }
    }

    private func handleVideo(_ sampleBuffer: CMSampleBuffer) {
        guard CMSampleBufferGetNumSamples(sampleBuffer) > 0,
              CMSampleBufferIsValid(sampleBuffer),
              let imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        _ = imageBuffer
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
           let status = attachments.first?[.status] as? Int,
           SCFrameStatus(rawValue: status) != .complete {
            return
        }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard let writer = assetWriter else { return }

        if !writerConfigured {
            guard configureWriter(from: sampleBuffer) else { return }
        }
        if writer.status == .unknown {
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: timestamp)
            sessionStartTime = timestamp
        }
        guard writer.status == .writing, let input = videoInput, input.isReadyForMoreMediaData else { return }
        if input.append(sampleBuffer) {
            lastVideoTime = timestamp
            if let start = sessionStartTime {
                let duration = CMTimeGetSeconds(CMTimeSubtract(timestamp, start))
                if duration.isFinite && duration >= 0 { recordedDuration = duration }
            }
        }
    }

    private func handleAudio(_ sampleBuffer: CMSampleBuffer) {
        guard audioEnabled,
              CMSampleBufferIsValid(sampleBuffer),
              CMSampleBufferGetNumSamples(sampleBuffer) > 0,
              let writer = assetWriter,
              writerConfigured, writer.status == .writing,
              let start = sessionStartTime else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard CMTimeCompare(pts, start) >= 0 else { return }

        if !audioConfigured {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128_000
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else {
                audioConfigured = true
                return
            }
            writer.add(input)
            audioInput = input
            audioConfigured = true
        }
        guard let audioInput else { return }
        if audioInput.isReadyForMoreMediaData {
            audioInput.append(sampleBuffer)
        }
    }

    private func configureWriter(from sampleBuffer: CMSampleBuffer) -> Bool {
        guard let writer = assetWriter,
              let fmt = CMSampleBufferGetFormatDescription(sampleBuffer) else { return false }
        let dims = CMVideoFormatDescriptionGetDimensions(fmt)
        let width = (Int(dims.width) + 1) & ~1
        let height = (Int(dims.height) + 1) & ~1
        let isHigh = quality != .low
        let fpsFactor = fps > 30 ? 1.25 : 1.0
        let bitrate = Int(Double(width * height) * (isHigh ? 8.0 : 4.0) * fpsFactor)

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(1_000_000, bitrate),
                AVVideoProfileLevelKey: isHigh ? AVVideoProfileLevelH264HighAutoLevel : AVVideoProfileLevelH264MainAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: fps * 2,
                AVVideoAllowFrameReorderingKey: true
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true
        input.transform = .identity
        guard writer.canAdd(input) else { return false }
        writer.add(input)
        videoInput = input
        writerConfigured = true
        return true
    }
}
