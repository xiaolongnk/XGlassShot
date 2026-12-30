import ArgumentParser
import AppKit
import ScreenCaptureKit
import AVFoundation
import Foundation

// Alias to avoid shadowing by ArgumentParser's static exit(_:)
private func processExit(_ code: Int32) -> Never { Foundation.exit(code) }

// MARK: - State file

private let stateFilePath = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".glasscap-cli-state.json").path

private struct RecordingState: Codable {
    var recording: Bool
    var output_path: String
    var start_time: Double
    var daemon_pid: Int32
}

private func readState() -> RecordingState? {
    guard let data = FileManager.default.contents(atPath: stateFilePath) else { return nil }
    return try? JSONDecoder().decode(RecordingState.self, from: data)
}

private func writeState(_ state: RecordingState) throws {
    let data = try JSONEncoder().encode(state)
    try data.write(to: URL(fileURLWithPath: stateFilePath))
}

private func removeState() {
    try? FileManager.default.removeItem(atPath: stateFilePath)
}

// MARK: - record (direct foreground recording + start/stop subcommands)

@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct RecordCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "record",
        abstract: "Record a window or screen directly (foreground), or use `record start` / `record stop`.",
        subcommands: [RecordStart.self, RecordStop.self]
    )

    @Option(name: .long, help: "Screen index (from `xglassshot screens`). Defaults to primary screen.")
    var screen: Int = 0

    @Option(name: .long, help: "Capture region as x,y,w,h in integer points (top-left origin). Defaults to full screen.")
    var region: String?

    @Option(name: .long, help: "Record a single visible app window via ScreenCaptureKit: app name substring (e.g. QuietFox, LumaBar, HappyDiary) or bundle identifier. Chooses the largest visible window.")
    var app: String?

    @Option(name: .long, help: "Record an exact visible window by its window_id (see `xglassshot windows`).")
    var windowId: Int?

    @Option(name: .long, help: "Breathing padding in points around a window capture region so no edge is clipped. Defaults to 0.")
    var padding: Int = 0

    @Option(name: .long, help: "Recording quality: 4k (default, true 2x Retina capped 3840×2160, 24–35 Mbps) or 1080p (1920×1080 cap, 12–16 Mbps).")
    var quality: String = "4k"

    @Option(name: .long, help: "Record for N seconds in the foreground, then stop and finalize. Omit to record until SIGINT/SIGTERM.")
    var duration: Double?

    @Flag(name: .customLong("no-cursor"), help: "Hide the mouse pointer in the recording (cursor-free product demos).")
    var noCursor: Bool = false

    @Flag(name: .long, help: "Capture system audio alongside the screen.")
    var audio: Bool = false

    @Flag(name: .long, help: "Capture microphone audio and mix it with system audio into AAC 48 kHz stereo 192 kbps.")
    var mic: Bool = false

    @Flag(name: .customLong("raw-mic"), help: "Disable microphone noise suppression (Apple voice processing + 80 Hz high-pass/noise gate). Off by default: suppression is ON whenever --mic is used.")
    var rawMic: Bool = false

    @Option(name: .long, help: "Capture frame rate in frames per second (15–60). Defaults to 60.")
    var fps: Int = 60

    @Option(name: .long, help: "Studio Stage backdrop: clean, aurora, peach, obsidian, ocean, midnight, slate, sunset, sage, lavender, cream, mesh-indigo, or none for the raw single-window capture.")
    var backdrop: String?

    @Option(name: .long, help: "Custom backdrop image path (PNG/JPEG/HEIC/WebP). Overrides --backdrop presets.")
    var backdropImage: String?

    @Option(name: .long, help: "Gaussian blur radius (0–40) applied to --backdrop-image. Defaults to 0.")
    var backdropBlur: Double = 0

    @Option(name: .long, help: "Output aspect ratio for Studio Stage framing: auto, 16:9, or 9:16. Defaults to auto (original).")
    var aspect: String = "original"

    @Option(name: .long, help: "Output preset: master (high bitrate MP4), social (< 3 MB MP4), or gif. Defaults to master.")
    var preset: String = "master"

    @Option(name: [.long, .customLong("out")], help: "Output file path (--out is an alias). Defaults to ~/Movies/XGlassShot/lumicat-<timestamp>.<ext>.")
    var output: String?

    @Option(name: .long, help: "Destination directory for a unique automatic filename. Cannot be combined with --output.")
    var directory: String?

    @Option(name: .long, help: "Automatic filename prefix; default: lumicat. Cannot be combined with --output.")
    var prefix: String?

    func run() async throws {
        do { try await recordForeground() }
        catch { JSONOutput.failure(error.localizedDescription) }
    }

    private func recordForeground() async throws {
        guard let parsedQuality = PixelQuality(cliValue: quality) else {
            JSONOutput.failure("Invalid --quality. Expected 4k or 1080p.")
        }
        guard padding >= 0 else {
            JSONOutput.failure("Invalid --padding. Expected a non-negative integer in points.")
        }
        guard fps >= 1 && fps <= 120 else {
            JSONOutput.failure("Invalid --fps. Expected an integer between 1 and 120 (typical: 30 or 60).")
        }
        if let duration, !(duration > 0) {
            JSONOutput.failure("Invalid --duration. Expected a positive number of seconds.")
        }
        if app != nil && windowId != nil {
            JSONOutput.failure("Use either --app or --window-id, not both.")
        }
        if output != nil && (directory != nil || prefix != nil) {
            throw CaptureDestination.DestinationError.conflictingOptions
        }

        var parsedBackdrop: VideoBackdrop?
        if let backdrop {
            guard let selection = RecordBackdropSelection(cliValue: backdrop) else {
                JSONOutput.failure("Invalid --backdrop '\(backdrop)'. Use one of: \(RecordBackdropSelection.acceptedNames).")
            }
            parsedBackdrop = selection.studioBackdrop
        }
        guard backdropBlur.isFinite, backdropBlur >= RecordBackdropImage.blurRange.lowerBound,
              backdropBlur <= RecordBackdropImage.blurRange.upperBound else {
            JSONOutput.failure("Invalid --backdrop-blur \(backdropBlur). Expected a number between 0 and 40.")
        }
        var customBackdropImage: RecordBackdropImage?
        if let backdropImage {
            do {
                customBackdropImage = try RecordBackdropImageResolver.resolve(path: backdropImage, blurRadius: backdropBlur)
            } catch {
                JSONOutput.failure(error.localizedDescription)
            }
        }
        guard let parsedAspect = VideoAspect(cliValue: aspect) else {
            JSONOutput.failure("Invalid --aspect. Expected auto, 16:9, or 9:16.")
        }
        guard let parsedPreset = VideoExportPreset(cliValue: preset) else {
            JSONOutput.failure("Invalid --preset. Expected master, social, or gif.")
        }
        let beautifying = parsedBackdrop != nil || customBackdropImage != nil

        PermissionCheck.requireScreenRecording()

        var targetScreen = screen
        var effectiveRegion = region
        var targetWindowID: Int?

        if app != nil || windowId != nil {
            if region != nil { JSONOutput.failure("Do not combine --app/--window-id with --region.") }
            let window = try await WindowService.resolveForScreenCapture(app: app, windowID: windowId)
            if padding == 0 {
                targetWindowID = window.window_id
            } else {
                let placement = try CaptureTargetBuilder.placement(for: window, padding: CGFloat(padding))
                targetScreen = placement.screenIndex
                effectiveRegion = CaptureTargetBuilder.regionString(placement.region)
            }
        } else {
            if padding > 0 { JSONOutput.failure("--padding requires --app or --window-id.") }
            let screens = NSScreen.screens
            guard targetScreen >= 0, targetScreen < screens.count else {
                JSONOutput.failure("Screen index is out of range. Use `xglassshot screens` to list displays.")
            }
            _ = try CaptureRegion.parse(region, size: screens[targetScreen].frame.size)
        }

        // Resolve output path and final extension.
        var outputURL = try CaptureDestination.resolve(output: output, directory: directory, prefix: prefix, recording: true)
        if beautifying {
            let ext = parsedPreset.preferredExtension
            if output == nil || outputURL.pathExtension.lowercased() != ext {
                outputURL = outputURL.deletingPathExtension().appendingPathExtension(ext)
            }
        }
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            JSONOutput.failure("Output already exists. No recording was started.")
        }

        let captureURL = beautifying
            ? outputURL.deletingLastPathComponent().appendingPathComponent(".lumicat-capture-\(UUID().uuidString).mov")
            : outputURL
        try FileManager.default.createDirectory(at: captureURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let session: ScreenCaptureSession
        do {
            session = try ScreenCaptureSession(
                outputURL: captureURL,
                quality: parsedQuality,
                fps: fps,
                audioEnabled: audio,
                micEnabled: mic,
                micNoiseSuppressionEnabled: !rawMic
            )
        } catch {
            JSONOutput.failure("Could not create the recording writer: \(error.localizedDescription)")
        }
        let (filter, config) = try await CaptureTargetBuilder.buildFilterAndConfig(
            screen: targetScreen,
            region: effectiveRegion,
            windowId: targetWindowID,
            quality: parsedQuality,
            noCursor: noCursor,
            audio: audio,
            mic: mic,
            fps: fps
        )
        try await session.start(filter: filter, configuration: config)

        if let duration {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
        } else {
            await waitForStopSignal()
        }

        await session.stopAndFinish()

        if beautifying {
            let options = VideoBeautifyOptions(
                backdrop: parsedBackdrop ?? .aurora,
                aspect: parsedAspect,
                preset: parsedPreset,
                backdropImageURL: customBackdropImage?.url,
                backdropBlurRadius: customBackdropImage?.blurRadius ?? 0
            )
            do {
                let result = try await VideoBeautifyExporter.export(input: captureURL, output: outputURL, options: options)
                try? FileManager.default.removeItem(at: captureURL)
                RecordingFileHygiene.cleanupFaststartSidecars(for: captureURL)
                JSONOutput.success(RecordDirectResponse(
                    status: "recorded",
                    output: outputURL.path,
                    path: outputURL.path,
                    duration_s: result.duration,
                    width: result.width,
                    height: result.height,
                    fps: fps,
                    bytes: result.byteSize,
                    frames: result.frameCount,
                    backdrop: customBackdropImage == nil ? result.backdrop.rawValue : "custom-image",
                    aspect: result.aspect.rawValue,
                    preset: result.preset.rawValue,
                    cursor: !noCursor,
                    audio: audio || mic,
                    mic: mic,
                    mic_noise_suppression: mic && !rawMic,
                    quality: parsedQuality.recordingTier.rawValue,
                    backdrop_image: customBackdropImage?.url.path,
                    backdrop_blur: customBackdropImage?.blurRadius
                ))
            } catch {
                try? FileManager.default.removeItem(at: captureURL)
                RecordingFileHygiene.cleanupFaststartSidecars(for: captureURL)
                try? FileManager.default.removeItem(at: outputURL)
                JSONOutput.failure(error.localizedDescription)
            }
        }

        if beautifying {
            try? FileManager.default.removeItem(at: captureURL)
            RecordingFileHygiene.cleanupFaststartSidecars(for: captureURL)
        }
        let asset = AVURLAsset(url: outputURL)
        let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        guard let track = videoTracks.first,
              let naturalSize = try? await track.load(.naturalSize),
              let assetDuration = try? await asset.load(.duration),
              assetDuration.seconds.isFinite, assetDuration.seconds > 0 else {
            JSONOutput.failure("Recording did not produce a playable video.")
        }
        JSONOutput.success(RecordDirectResponse(
            status: "recorded",
            output: outputURL.path,
            path: outputURL.path,
            duration_s: assetDuration.seconds,
            width: Int(naturalSize.width),
            height: Int(naturalSize.height),
            fps: fps,
            bytes: 0,
            frames: 0,
            backdrop: nil,
            aspect: nil,
            preset: nil,
            cursor: !noCursor,
            audio: audio || mic,
            mic: mic,
            mic_noise_suppression: mic && !rawMic,
            quality: parsedQuality.recordingTier.rawValue,
            backdrop_image: nil,
            backdrop_blur: nil
        ))
    }

    private func waitForStopSignal() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let queue = DispatchQueue(label: "com.lumicat.record.signal")
            var resumed = false
            let finish: () -> Void = {
                guard !resumed else { return }
                resumed = true
                continuation.resume()
            }
            let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: queue)
            intSource.setEventHandler(handler: finish)
            intSource.resume()
            let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: queue)
            termSource.setEventHandler(handler: finish)
            termSource.resume()
            signal(SIGINT, SIG_IGN)
            signal(SIGTERM, SIG_IGN)
            _ = intSource
            _ = termSource
        }
    }
}

struct RecordDirectResponse: Encodable {
    let status: String
    let output: String
    let path: String
    let duration_s: Double
    let width: Int
    let height: Int
    let fps: Int
    let bytes: Int64
    let frames: Int
    let backdrop: String?
    let aspect: String?
    let preset: String?
    let cursor: Bool
    let audio: Bool
    let mic: Bool
    let mic_noise_suppression: Bool
    let quality: String
    let backdrop_image: String?
    let backdrop_blur: Double?
}

// MARK: - record start

@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct RecordStart: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "start",
        abstract: "Start a screen recording in the background."
    )

    @Option(name: .long, help: "Screen index (from `xglassshot screens`). Defaults to primary screen.")
    var screen: Int = 0

    @Option(name: .long, help: "Capture region as x,y,w,h in integer points (top-left origin). Defaults to full screen.")
    var region: String?

    @Option(name: .long, help: "Record a single visible app window via ScreenCaptureKit: app name substring (e.g. QuietFox, LumaBar, HappyDiary) or bundle identifier. Chooses the largest visible window.")
    var app: String?

    @Option(name: .long, help: "Record an exact visible window by its window_id (see `xglassshot windows`).")
    var windowId: Int?

    @Option(name: .long, help: "Breathing padding in points around a window capture region so no edge is clipped. Defaults to 0.")
    var padding: Int = 0

    @Option(name: .long, help: "Recording quality: 4k (default, true 2x Retina capped 3840×2160, 24–35 Mbps) or 1080p (1920×1080 cap, 12–16 Mbps).")
    var quality: String = "4k"

    @Flag(name: .customLong("no-cursor"), help: "Hide the mouse pointer in the recording.")
    var noCursor: Bool = false

    @Flag(name: .long, help: "Capture system audio alongside the screen.")
    var audio: Bool = false

    @Flag(name: .long, help: "Capture microphone audio and mix it with system audio into AAC 48 kHz stereo 192 kbps.")
    var mic: Bool = false

    @Flag(name: .customLong("raw-mic"), help: "Disable microphone noise suppression (Apple voice processing + 80 Hz high-pass/noise gate). Off by default: suppression is ON whenever --mic is used.")
    var rawMic: Bool = false

    @Option(name: .long, help: "Capture frame rate in frames per second (15–60). Defaults to 60.")
    var fps: Int = 60

    @Option(name: .long, help: "Output file path. Defaults to ~/Movies/XGlassShot/xglassshot-<timestamp>.mov.")
    var output: String?

    @Option(name: .long, help: "Destination directory for a unique recording filename. Cannot be combined with --output.")
    var directory: String?

    @Option(name: .long, help: "Automatic filename prefix; default: xglassshot. Cannot be combined with --output.")
    var prefix: String?

    func run() async throws {
        do { try await start() }
        catch { JSONOutput.failure(error.localizedDescription) }
    }

    private func start() async throws {
        guard let parsedQuality = PixelQuality(cliValue: quality) else {
            JSONOutput.failure("Invalid --quality. Expected 4k or 1080p.")
        }
        guard padding >= 0 else {
            JSONOutput.failure("Invalid --padding. Expected a non-negative integer in points.")
        }
        guard fps >= 1 && fps <= 120 else {
            JSONOutput.failure("Invalid --fps. Expected an integer between 1 and 120 (typical: 30 or 60).")
        }
        if app != nil && windowId != nil {
            JSONOutput.failure("Use either --app or --window-id, not both.")
        }
        if output != nil && (directory != nil || prefix != nil) { throw CaptureDestination.DestinationError.conflictingOptions }
        PermissionCheck.requireScreenRecording()

        if let existing = readState(), existing.recording {
            JSONOutput.failure("A recording is already in progress (PID \(existing.daemon_pid)). Run `xglassshot record stop` first.")
        }

        var targetScreen = screen
        var effectiveRegion = region
        var targetWindowID: Int?

        if app != nil || windowId != nil {
            if region != nil { JSONOutput.failure("Do not combine --app/--window-id with --region.") }
            let window = try await WindowService.resolveForScreenCapture(app: app, windowID: windowId)
            if padding == 0 {
                targetWindowID = window.window_id
            } else {
                let placement = try CaptureTargetBuilder.placement(for: window, padding: CGFloat(padding))
                targetScreen = placement.screenIndex
                effectiveRegion = CaptureTargetBuilder.regionString(placement.region)
            }
        } else {
            if padding > 0 { JSONOutput.failure("--padding requires --app or --window-id.") }
            let screens = NSScreen.screens
            guard targetScreen >= 0, targetScreen < screens.count else {
                JSONOutput.failure("Screen index is out of range. Use `xglassshot screens` to list displays.")
            }
            _ = try CaptureRegion.parse(region, size: screens[targetScreen].frame.size)
        }

        // Resolve output path
        let outputURL = try CaptureDestination.resolve(output: output, directory: directory, prefix: prefix, recording: true)
        guard !FileManager.default.fileExists(atPath: outputURL.path) else { JSONOutput.failure("Output already exists. No recording was started.") }

        // Build daemon arguments
        let execPath = CommandLine.arguments[0]
        var args: [String] = ["_record-daemon", "--output", outputURL.path, "--quality", parsedQuality.rawValue, "--fps", "\(fps)"]
        if noCursor { args.append("--no-cursor") }
        if audio { args.append("--audio") }
        if mic { args.append("--mic") }
        if rawMic { args.append("--raw-mic") }
        if let wid = targetWindowID {
            args += ["--window-id", "\(wid)"]
        } else {
            args += ["--screen", "\(targetScreen)"]
            if let r = effectiveRegion { args += ["--region", r] }
        }

        // Spawn daemon detached
        let process = Process()
        process.executableURL = URL(fileURLWithPath: execPath)
        process.arguments = args

        // Detach: no pipe, no parent wait
        process.standardInput  = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError  = FileHandle.nullDevice

        try process.run()
        let pid = process.processIdentifier

        // Give it 0.5s to start
        try await Task.sleep(nanoseconds: 500_000_000)

        // Verify it is alive
        guard kill(pid, 0) == 0 else {
            JSONOutput.failure("Daemon process (PID \(pid)) failed to start.")
        }

        // Persist state
        let state = RecordingState(
            recording: true,
            output_path: outputURL.path,
            start_time: Date().timeIntervalSince1970,
            daemon_pid: pid
        )
        try writeState(state)

        JSONOutput.success(RecordStartResponse(status: "recording", output: outputURL.path))
    }
}

// MARK: - record stop

@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct RecordStop: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stop",
        abstract: "Stop the current screen recording."
    )

    func run() async throws {
        guard let state = readState(), state.recording else {
            JSONOutput.failure("No recording is in progress.")
        }

        let pid = state.daemon_pid
        let outputPath = state.output_path

        // Signal daemon to stop
        if kill(pid, SIGTERM) != 0 {
            removeState()
            JSONOutput.failure("Failed to signal recording daemon (PID \(pid)). It may have already exited.")
        }

        // Wait for the output file to stop growing (daemon is finalising)
        let outputURL = URL(fileURLWithPath: outputPath)
        let deadline = Date().addingTimeInterval(10)
        var lastSize: Int64 = -1
        var stableCount = 0
        var mediaDuration: Double?

        while Date() < deadline {
            try await Task.sleep(nanoseconds: 100_000_000) // 100 ms

            let attrs = try? FileManager.default.attributesOfItem(atPath: outputPath)
            let size = (attrs?[.size] as? Int64) ?? 0

            if size > 0 && size == lastSize {
                stableCount += 1
                if stableCount >= 3 {
                    let asset = AVURLAsset(url: outputURL)
                    if let duration = try? await asset.load(.duration), duration.seconds.isFinite, duration.seconds > 0,
                       let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty {
                        mediaDuration = duration.seconds
                        break
                    }
                }
            } else {
                stableCount = 0
            }
            lastSize = size
        }

        removeState()

        guard let duration = mediaDuration else {
            JSONOutput.failure("Recording did not finalize into a playable video. Any output was retained at \(outputPath).")
        }
        JSONOutput.success(RecordStopResponse(path: outputURL.path, duration_s: duration))
    }
}

// MARK: - _record-daemon (hidden background worker)

@available(macOS 10.15, macCatalyst 13, iOS 13, tvOS 13, watchOS 6, *)
struct RecordDaemon: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "_record-daemon",
        abstract: "Internal background recording daemon. Do not call directly.",
        shouldDisplay: false
    )

    @Option(name: .long, help: "Output file path.")
    var output: String

    @Option(name: .long, help: "Screen index.")
    var screen: Int = 0

    @Option(name: .long, help: "Capture region as x,y,w,h.")
    var region: String?

    @Option(name: .long, help: "Visible window_id to record pixel-exactly (window-only filter).")
    var windowId: Int?

    @Option(name: .long, help: "Quality: 4k (default) or 1080p.")
    var quality: String = "4k"

    @Flag(name: .customLong("no-cursor"), help: "Hide the cursor.")
    var noCursor: Bool = false

    @Flag(name: .long, help: "Capture system audio.")
    var audio: Bool = false

    @Flag(name: .long, help: "Capture microphone audio mixed with system audio.")
    var mic: Bool = false

    @Flag(name: .customLong("raw-mic"), help: "Disable microphone noise suppression.")
    var rawMic: Bool = false

    @Option(name: .long, help: "Capture frame rate.")
    var fps: Int = 60

    func run() async throws {
        guard let parsedQuality = PixelQuality(cliValue: quality) else { processExit(1) }
        let outputURL = URL(fileURLWithPath: (output as NSString).expandingTildeInPath)

        let session: ScreenCaptureSession
        do {
            session = try ScreenCaptureSession(
                outputURL: outputURL,
                quality: parsedQuality,
                fps: fps,
                audioEnabled: audio,
                micEnabled: mic,
                micNoiseSuppressionEnabled: !rawMic
            )
        } catch {
            processExit(1)
        }
        let (filter, config): (SCContentFilter, SCStreamConfiguration)
        do {
            (filter, config) = try await CaptureTargetBuilder.buildFilterAndConfig(
                screen: screen,
                region: region,
                windowId: windowId,
                quality: parsedQuality,
                noCursor: noCursor,
                audio: audio,
                mic: mic,
                fps: fps
            )
            try await session.start(filter: filter, configuration: config)
        } catch {
            processExit(1)
        }

        // Install SIGTERM handler — stops and finalises the recording then exits
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        signal(SIGTERM, SIG_IGN)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            src.setEventHandler {
                src.cancel()
                Task {
                    await session.stopAndFinish()
                    continuation.resume()
                }
            }
            src.resume()
        }
        src.cancel()
        processExit(0)
    }
}
