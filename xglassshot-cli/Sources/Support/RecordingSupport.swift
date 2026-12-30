import AppKit
import AVFoundation
import Foundation
import ImageIO
import ScreenCaptureKit

// MARK: - Recording file hygiene

nonisolated enum RecordingFileHygiene {
    /// AVAssetWriter's faststart optimization can leave hidden `.<name>.sb-*`
    /// sidecars next to the target. Remove them once finalization completes so
    /// only the real recording remains in the user's folder.
    static func cleanupFaststartSidecars(for url: URL) {
        let directory = url.deletingLastPathComponent()
        let prefix = url.lastPathComponent + "."
        guard let items = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for item in items {
            let name = item.lastPathComponent
            if name.hasPrefix(prefix) && (name.contains(".sb-") || name.hasPrefix(".")) {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }
}

// MARK: - Record backdrop selection (v2.2 Studio Stage)

/// CLI-facing backdrop choice for `xglassshot record`.
/// `none` keeps the raw single-window capture; every other value composites
/// the window centered over LumiCat's studio stage.
nonisolated enum RecordBackdropSelection: Equatable, Sendable {
    case none
    case studio(VideoBackdrop)

    static let studioPresets: [VideoBackdrop] = VideoBackdrop.allCases

    init?(cliValue: String) {
        let normalized = cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "none", "off", "raw":
            self = .none
        default:
            guard let preset = VideoBackdrop(cliValue: normalized) else { return nil }
            self = .studio(preset)
        }
    }

    var studioBackdrop: VideoBackdrop? {
        switch self {
        case .none: return nil
        case .studio(let preset): return preset
        }
    }

    static var acceptedNames: String {
        let presets = studioPresets.map(\.rawValue).joined(separator: ", ")
        return "\(presets), none"
    }
}

// MARK: - Custom backdrop image (v2.2.1 Studio Stage wallpaper)

/// Validated `--backdrop-image` / `--backdrop-blur` options for `xglassshot record`.
nonisolated struct RecordBackdropImage: Equatable, Sendable {
    let url: URL
    let blurRadius: Double

    static let blurRange: ClosedRange<Double> = 0...40
}

nonisolated enum RecordBackdropImageError: LocalizedError, Equatable {
    case emptyPath
    case notFound(String)
    case unreadable(String)
    case invalidBlur(Double)

    var errorDescription: String? {
        switch self {
        case .emptyPath:
            return "Invalid --backdrop-image. Expected a non-empty image path."
        case .notFound(let path):
            return "Backdrop image not found: \(path). Provide a readable PNG, JPEG, HEIC, or WebP image."
        case .unreadable(let path):
            return "Could not read backdrop image: \(path). Provide a readable PNG, JPEG, HEIC, or WebP image."
        case .invalidBlur(let value):
            return "Invalid --backdrop-blur \(value). Expected a number between 0 and 40."
        }
    }
}

/// Fail-closed validation for custom backdrop wallpapers before a recording starts.
nonisolated enum RecordBackdropImageResolver {
    static func resolve(path: String, blurRadius: Double) throws -> RecordBackdropImage {
        guard blurRadius.isFinite, blurRadius >= RecordBackdropImage.blurRange.lowerBound,
              blurRadius <= RecordBackdropImage.blurRange.upperBound else {
            throw RecordBackdropImageError.invalidBlur(blurRadius)
        }
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RecordBackdropImageError.emptyPath }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: url.path) else {
            throw RecordBackdropImageError.notFound(url.path)
        }
        guard fileManager.isReadableFile(atPath: url.path),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0 else {
            throw RecordBackdropImageError.unreadable(url.path)
        }
        return RecordBackdropImage(url: url, blurRadius: blurRadius)
    }
}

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

    /// Backing scale of the display hosting a top-left-origin CGWindow rect.
    static func backingScale(forWindowRect windowRect: CGRect) -> CGFloat {
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else { return 2.0 }
        var bestIndex = 0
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
            }
        }
        let scale = screens.indices.contains(bestIndex) ? screens[bestIndex].backingScaleFactor : 2.0
        return RecordingSpec.normalizedBackingScale(scale)
    }

    private static func findDisplay(for screen: NSScreen, in displays: [SCDisplay]) -> SCDisplay? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return displays.first(where: { $0.displayID == num.uint32Value })
    }

    /// Builds the ScreenCaptureKit filter and configuration for a recording.
    /// True 2x Retina physical pixel sizing (capped 4K/1080p), cursor-free
    /// capture, system audio, microphone audio and custom frame rate.
    @available(macOS 14.0, *)
    static func buildFilterAndConfig(
        screen: Int,
        region: String?,
        windowId: Int?,
        quality: PixelQuality,
        noCursor: Bool,
        audio: Bool,
        mic: Bool = false,
        fps: Int
    ) async throws -> (filter: SCContentFilter, config: SCStreamConfiguration) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        let tier = quality.recordingTier

        if let windowId {
            guard let targetWindow = content.windows.first(where: { $0.windowID == CGWindowID(windowId) }) else {
                throw CaptureTargetError.windowUnavailable(windowId)
            }
            let frame = targetWindow.frame
            let backingScale = backingScale(forWindowRect: frame)
            let pixelSize = RecordingSpec.targetPixelSize(
                logicalSize: frame.size,
                backingScale: backingScale,
                tier: tier
            )
            filter = SCContentFilter(desktopIndependentWindow: targetWindow)
            config.width = max(2, Int(pixelSize.width))
            config.height = max(2, Int(pixelSize.height))
        } else {
            let nsScreens = NSScreen.screens
            guard screen >= 0 && screen < nsScreens.count else {
                throw CaptureTargetError.screenOutOfRange(screen, nsScreens.count)
            }
            let nsScreen = nsScreens[screen]
            let captureRegion = try region.map { try parseRegion($0, screen: nsScreen) }
                ?? CGRect(origin: .zero, size: nsScreen.frame.size)
            let pixelSize = RecordingSpec.targetPixelSize(
                logicalSize: captureRegion.size,
                backingScale: nsScreen.backingScaleFactor,
                tier: tier
            )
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
            config.width = max(2, Int(pixelSize.width))
            config.height = max(2, Int(pixelSize.height))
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
    private let micEnabled: Bool
    private let micNoiseSuppressionEnabled: Bool
    private let fileType: AVFileType

    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var mixer: StereoAudioMixer?
    private var microphoneEngine: MicrophoneCaptureEngine?
    private var writerConfigured = false
    private var isRecording = true
    private var sessionStartTime: CMTime?
    private var lastVideoTime: CMTime?
    private var finished = false
    private let frameInterval: CMTime
    private var lastSourceSample: CMSampleBuffer?
    private var nextGridIndex = 1
    private var firstFrameWallTime: Date?
    private var lastSourceOffset: TimeInterval = 0

    init(
        outputURL: URL,
        quality: PixelQuality,
        fps: Int,
        audioEnabled: Bool,
        micEnabled: Bool = false,
        micNoiseSuppressionEnabled: Bool = true
    ) throws {
        self.outputURL = outputURL
        self.quality = quality
        self.fps = VideoBeautifyMath.normalizedFPS(fps)
        self.audioEnabled = audioEnabled
        self.micEnabled = micEnabled
        self.micNoiseSuppressionEnabled = micNoiseSuppressionEnabled
        self.fileType = outputURL.pathExtension.lowercased() == "mp4" ? .mp4 : .mov
        self.frameInterval = CMTime(value: 1, timescale: CMTimeScale(self.fps))
        super.init()
        do {
            let writer = try AVAssetWriter(outputURL: outputURL, fileType: fileType)
            writer.shouldOptimizeForNetworkUse = true
            // AVAssetWriter requires all inputs to be added before startWriting().
            if audioEnabled || micEnabled {
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: StereoAudioMixer.sampleRate,
                    AVNumberOfChannelsKey: StereoAudioMixer.channelCount,
                    AVEncoderBitRateKey: StereoAudioMixer.bitrate
                ])
                input.expectsMediaDataInRealTime = true
                if writer.canAdd(input) {
                    writer.add(input)
                    audioInput = input
                }
            }
            assetWriter = writer
        } catch {
            throw error
        }
    }

    /// Attaches screen and (optionally) system-audio / microphone outputs and starts capture.
    /// Microphone capture uses Apple AVAudioEngine + voice processing (AI noise
    /// suppression + AEC) with graceful fallback to ScreenCaptureKit's mic stream.
    func start(filter: SCContentFilter, configuration: SCStreamConfiguration) async throws {
        var useSCKMicFallback = false
        if micEnabled {
            let candidate = MicrophoneCaptureEngine(
                noiseSuppressionEnabled: micNoiseSuppressionEnabled,
                queue: writerQueue
            ) { [weak self] sample in
                self?.handleAudio(sample, source: .microphone)
            }
            do {
                try candidate.start()
                microphoneEngine = candidate
            } catch {
                useSCKMicFallback = true
            }
        }
        if useSCKMicFallback {
            if #available(macOS 15.0, *) {
                configuration.captureMicrophone = true
                configuration.capturesAudio = true
                configuration.sampleRate = 48_000
                configuration.channelCount = 2
                configuration.excludesCurrentProcessAudio = true
            }
        }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        self.stream = stream
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: writerQueue)
        if audioEnabled {
            // Audio is best-effort: never fail a video recording if audio cannot attach.
            try? stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: writerQueue)
        }
        if micEnabled && useSCKMicFallback {
            if #available(macOS 15.0, *) {
                try? stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: writerQueue)
            }
        }
        do {
            try await stream.startCapture()
        } catch {
            microphoneEngine?.stop()
            microphoneEngine = nil
            throw error
        }
    }

    /// Stops capture, finalizes the file off-main, and returns when complete.
    func stopAndFinish() async {
        isRecording = false
        microphoneEngine?.stop()
        microphoneEngine = nil
        if let stream {
            try? await stream.stopCapture()
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writerQueue.async { [weak self] in
                guard let self, !self.finished, let writer = self.assetWriter else {
                    continuation.resume()
                    return
                }
                self.flushConstantFrameRateVideo()
                self.finished = true
                guard writer.status == .writing else {
                    if writer.status == .unknown { writer.cancelWriting() }
                    continuation.resume()
                    return
                }
                self.mixer?.finish()
                self.videoInput?.markAsFinished()
                self.audioInput?.markAsFinished()
                writer.finishWriting {
                    self.writerQueue.async {
                        RecordingFileHygiene.cleanupFaststartSidecars(for: self.outputURL)
                        continuation.resume()
                    }
                }
            }
        }
    }

    /// Cancels an unfinished recording and removes the partial file.
    func cancel() {
        isRecording = false
        microphoneEngine?.stop()
        microphoneEngine = nil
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
            handleAudio(sampleBuffer, source: .system)
        case .microphone:
            if #available(macOS 15.0, *) {
                handleAudio(sampleBuffer, source: .microphone)
            }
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
           let rawStatus = attachments.first?[.status] as? Int,
           let status = SCFrameStatus(rawValue: rawStatus) {
            // `.idle` frames still carry the last valid window image; keeping
            // them preserves constant 60fps cadence for static windows.
            guard status == .complete || status == .idle else { return }
            if status == .idle, CMSampleBufferGetImageBuffer(sampleBuffer) == nil {
                return
            }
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
        guard writer.status == .writing, let start = sessionStartTime else { return }
        let rawOffset = CMTimeGetSeconds(CMTimeSubtract(timestamp, start))
        guard rawOffset.isFinite, rawOffset >= 0 else { return }

        if firstFrameWallTime == nil {
            firstFrameWallTime = Date()
        }
        let interval = CMTimeGetSeconds(frameInterval)

        if let previous = lastSourceSample {
            // ScreenCaptureKit can deliver frames at a display-dependent
            // cadence (e.g. ~37.5fps on a 75Hz panel). Re-time onto a constant
            // fps grid so the recording is truly 60fps even for static windows.
            while Double(nextGridIndex) * interval + 0.001 < rawOffset {
                let slotPTS = CMTimeAdd(start, CMTime(seconds: Double(nextGridIndex) * interval,
                                                      preferredTimescale: 600))
                if appendRetimedVideo(previous, at: slotPTS) {
                    lastVideoTime = slotPTS
                    let duration = CMTimeGetSeconds(CMTimeSubtract(slotPTS, start))
                    if duration.isFinite && duration >= 0 { recordedDuration = duration }
                }
                nextGridIndex += 1
            }
        } else if appendVideoSample(sampleBuffer) {
            lastVideoTime = timestamp
            recordedDuration = 0
        }
        lastSourceSample = sampleBuffer
        lastSourceOffset = max(lastSourceOffset, rawOffset)
    }

    /// Flushes the final pending frame across every remaining 1/fps grid slot
    /// up to the observed capture duration, producing a constant-rate movie.
    private func flushConstantFrameRateVideo() {
        guard let writer = assetWriter, writer.status == .writing,
              let start = sessionStartTime, let last = lastSourceSample else { return }
        let interval = CMTimeGetSeconds(frameInterval)
        let elapsed = max(lastSourceOffset + interval,
                          Date().timeIntervalSince(firstFrameWallTime ?? Date()))
        var slot = nextGridIndex
        while Double(slot) * interval < elapsed {
            let slotPTS = CMTimeAdd(start, CMTime(seconds: Double(slot) * interval,
                                                  preferredTimescale: 600))
            if appendRetimedVideo(last, at: slotPTS) {
                lastVideoTime = slotPTS
                let duration = CMTimeGetSeconds(CMTimeSubtract(slotPTS, start))
                if duration.isFinite && duration >= 0 { recordedDuration = duration }
            }
            slot += 1
        }
        nextGridIndex = slot
    }

    private func appendRetimedVideo(_ source: CMSampleBuffer, at pts: CMTime) -> Bool {
        guard let imageBuffer = CMSampleBufferGetImageBuffer(source),
              let format = CMSampleBufferGetFormatDescription(source) else { return false }
        var timing = CMSampleTimingInfo(
            duration: frameInterval,
            presentationTimeStamp: pts,
            decodeTimeStamp: .invalid
        )
        var retimed: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: imageBuffer,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &retimed
        )
        guard status == noErr, let retimed else { return false }
        return appendVideoSample(retimed)
    }

    private func appendVideoSample(_ sample: CMSampleBuffer) -> Bool {
        guard let writer = assetWriter, writer.status == .writing,
              let input = videoInput else { return false }
        var spins = 0
        while !input.isReadyForMoreMediaData && writer.status == .writing && spins < 80 {
            Thread.sleep(forTimeInterval: 0.001)
            spins += 1
        }
        guard input.isReadyForMoreMediaData else { return false }
        return input.append(sample)
    }

    private func handleAudio(_ sampleBuffer: CMSampleBuffer, source: AudioSampleSource) {
        switch source {
        case .system: guard audioEnabled else { return }
        case .microphone: guard micEnabled else { return }
        }
        guard CMSampleBufferIsValid(sampleBuffer),
              CMSampleBufferGetNumSamples(sampleBuffer) > 0,
              let writer = assetWriter,
              writerConfigured, writer.status == .writing,
              let start = sessionStartTime else { return }

        guard audioInput != nil else { return }
        if mixer == nil {
            let newMixer = StereoAudioMixer(
                minimumPTS: start,
                systemEnabled: audioEnabled,
                microphoneEnabled: micEnabled,
                noiseSuppressionEnabled: micNoiseSuppressionEnabled
            ) { [weak self] mixedSample in
                guard let self, let input = self.audioInput, input.isReadyForMoreMediaData else { return }
                _ = input.append(mixedSample)
            }
            mixer = newMixer
        }
        mixer?.process(sampleBuffer, source: source)
    }

    private func configureWriter(from sampleBuffer: CMSampleBuffer) -> Bool {
        guard let writer = assetWriter,
              let fmt = CMSampleBufferGetFormatDescription(sampleBuffer) else { return false }
        let dims = CMVideoFormatDescriptionGetDimensions(fmt)
        let width = (Int(dims.width) + 1) & ~1
        let height = (Int(dims.height) + 1) & ~1
        let bitrate = RecordingSpec.videoBitrate(
            pixelSize: CGSize(width: width, height: height),
            fps: fps,
            tier: quality.recordingTier
        )

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: max(fps * 2, 30),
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
