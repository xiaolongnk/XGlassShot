import XCTest
import AVFoundation
import CoreGraphics
import CoreMedia
@testable import CaptureCore

final class RecordingSpecV21Tests: XCTestCase {

    // MARK: - True 2x Retina 4K pixel sizing

    func testTrue2xRetinaSizingCapsCleanlyAt4K() {
        // 16:9 logical region at true 2x Retina = exact 3840×2160 4K.
        XCTAssertEqual(
            RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 1920, height: 1080),
                                          backingScale: 2, tier: .ultra4k),
            CGSize(width: 3840, height: 2160)
        )
        // 5K Retina logical display (2560×1440 pt × 2 = 5120×2880) caps to 3840×2160.
        XCTAssertEqual(
            RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 2560, height: 1440),
                                          backingScale: 2, tier: .ultra4k),
            CGSize(width: 3840, height: 2160)
        )
        // Typical 800×600pt app window captures at native 2x Retina 1600×1200 (no upscaling).
        XCTAssertEqual(
            RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 800, height: 600),
                                          backingScale: 2, tier: .ultra4k),
            CGSize(width: 1600, height: 1200)
        )
        // Non-Retina 1x display stays at physical pixels, no fake 2x upscaling.
        XCTAssertEqual(
            RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 1280, height: 720),
                                          backingScale: 1, tier: .ultra4k),
            CGSize(width: 1280, height: 720)
        )
        // Missing/invalid backing scale defaults safely to true 2x Retina.
        XCTAssertEqual(
            RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 640, height: 360),
                                          backingScale: .nan, tier: .ultra4k),
            CGSize(width: 1280, height: 720)
        )
    }

    func testDualAppSideBySideRegionSizing() {
        // Two apps side by side at 720×900 pt each => 1440×900 pt region.
        let region = CGSize(width: 1440, height: 900)
        XCTAssertEqual(
            RecordingSpec.targetPixelSize(logicalSize: region, backingScale: 2, tier: .ultra4k),
            CGSize(width: 2880, height: 1800)
        )
        let hd = RecordingSpec.targetPixelSize(logicalSize: region, backingScale: 2, tier: .hd1080)
        XCTAssertEqual(hd, CGSize(width: 1728, height: 1080))
        XCTAssertLessThanOrEqual(hd.width / hd.height, 16.0 / 9.0 + 0.001)
        XCTAssertEqual(region.width / region.height, hd.width / hd.height, accuracy: 0.002)
    }

    func testHD1080CapsInside1920x1080AndKeepsEvenDimensions() {
        let full = RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 1920, height: 1080),
                                                 backingScale: 2, tier: .hd1080)
        XCTAssertEqual(full, CGSize(width: 1920, height: 1080))

        let window = RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 800, height: 600),
                                                   backingScale: 2, tier: .hd1080)
        XCTAssertEqual(window, CGSize(width: 1440, height: 1080))

        let odd = RecordingSpec.targetPixelSize(logicalSize: CGSize(width: 801, height: 601),
                                                backingScale: 2, tier: .ultra4k)
        XCTAssertEqual(Int(odd.width) % 2, 0)
        XCTAssertEqual(Int(odd.height) % 2, 0)
        XCTAssertGreaterThan(odd.width, 2)
    }

    // MARK: - H.264 High Profile bitrate envelopes

    func test4KBitrateStaysWithin24To35Mbps() {
        for fps in [30, 60] {
            for size in [CGSize(width: 3840, height: 2160),
                         CGSize(width: 2880, height: 1800),
                         CGSize(width: 1920, height: 1080),
                         CGSize(width: 1600, height: 1200)] {
                let bitrate = RecordingSpec.videoBitrate(pixelSize: size, fps: fps, tier: .ultra4k)
                XCTAssertGreaterThanOrEqual(bitrate, 24_000_000, "4K \(size) @\(fps)")
                XCTAssertLessThanOrEqual(bitrate, 35_000_000, "4K \(size) @\(fps)")
            }
        }
        let b30 = RecordingSpec.videoBitrate(pixelSize: CGSize(width: 3840, height: 2160), fps: 30, tier: .ultra4k)
        let b60 = RecordingSpec.videoBitrate(pixelSize: CGSize(width: 3840, height: 2160), fps: 60, tier: .ultra4k)
        XCTAssertGreaterThan(b60, b30)
        XCTAssertEqual(RecordingQualityTier.ultra4k.bitrateRange, 24_000_000...35_000_000)
    }

    func test1080pBitrateStaysWithin12To16Mbps() {
        for fps in [30, 60] {
            for size in [CGSize(width: 1920, height: 1080),
                         CGSize(width: 1728, height: 1080),
                         CGSize(width: 1440, height: 1080),
                         CGSize(width: 1280, height: 720)] {
                let bitrate = RecordingSpec.videoBitrate(pixelSize: size, fps: fps, tier: .hd1080)
                XCTAssertGreaterThanOrEqual(bitrate, 12_000_000, "1080p \(size) @\(fps)")
                XCTAssertLessThanOrEqual(bitrate, 16_000_000, "1080p \(size) @\(fps)")
            }
        }
        let b30 = RecordingSpec.videoBitrate(pixelSize: CGSize(width: 1920, height: 1080), fps: 30, tier: .hd1080)
        let b60 = RecordingSpec.videoBitrate(pixelSize: CGSize(width: 1920, height: 1080), fps: 60, tier: .hd1080)
        XCTAssertGreaterThan(b60, b30)
        XCTAssertEqual(RecordingQualityTier.hd1080.bitrateRange, 12_000_000...16_000_000)
    }

    func testQualityTierParsingAndMappings() {
        XCTAssertEqual(RecordingQualityTier(cliValue: "4K"), .ultra4k)
        XCTAssertEqual(RecordingQualityTier(cliValue: "1080p"), .hd1080)
        XCTAssertNil(RecordingQualityTier(cliValue: "8k"))
        XCTAssertEqual(RecordingQualityTier(cliValue: "high"), .ultra4k)
        XCTAssertEqual(RecordingQualityTier(cliValue: "low"), .hd1080)

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try? String(contentsOf: repoRoot.appendingPathComponent("XGlassShot/ShortcutsManager.swift"), encoding: .utf8)
        let shortcutsSource = source ?? ""
        XCTAssertTrue(shortcutsSource.contains("case ultra4k = \"4k\""))
        XCTAssertTrue(shortcutsSource.contains("case hd1080 = \"1080p\""))
        XCTAssertTrue(shortcutsSource.contains("var captureQuality: CaptureQuality = .ultra4k"))
        XCTAssertTrue(shortcutsSource.contains("captureQuality == .ultra4k"))
    }

    func testMicrophonePreferencesDefaultAndPersist() throws {
        let suiteName = "RecordingV21Tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        XCTAssertFalse(GlassCapPreferences.recordsMicrophone(in: defaults))
        GlassCapPreferences.setRecordsMicrophone(true, in: defaults)
        XCTAssertTrue(GlassCapPreferences.recordsMicrophone(in: defaults))
        GlassCapPreferences.setRecordsMicrophone(false, in: defaults)
        XCTAssertFalse(GlassCapPreferences.recordsMicrophone(in: defaults))

        // Noise suppression defaults ON whenever mic is enabled; can opt out to raw mic.
        XCTAssertTrue(GlassCapPreferences.micNoiseSuppressionEnabled(in: defaults))
        GlassCapPreferences.setMicNoiseSuppressionEnabled(false, in: defaults)
        XCTAssertFalse(GlassCapPreferences.micNoiseSuppressionEnabled(in: defaults))
        GlassCapPreferences.setMicNoiseSuppressionEnabled(true, in: defaults)
        XCTAssertTrue(GlassCapPreferences.micNoiseSuppressionEnabled(in: defaults))
    }
}

final class StereoAudioMixerTests: XCTestCase {

    private func makeFloat32SampleBuffer(
        sampleRate: Double,
        channels: Int,
        frames: Int,
        pts: CMTime,
        amplitude: Float
    ) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(4 * channels),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(4 * channels),
            mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var formatDescription: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDescription
        ), noErr)
        let format = try XCTUnwrap(formatDescription)
        var samples = [Float](repeating: amplitude, count: frames * channels)
        let byteCount = samples.count * MemoryLayout<Float>.size
        var blockBuffer: CMBlockBuffer?
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteCount,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteCount,
            flags: 0,
            blockBufferOut: &blockBuffer
        ), kCMBlockBufferNoErr)
        let block = try XCTUnwrap(blockBuffer)
        samples.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: byteCount)
        }
        var sampleBuffer: CMSampleBuffer?
        XCTAssertEqual(CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: block,
            formatDescription: format,
            sampleCount: CMItemCount(frames),
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        ), noErr)
        return try XCTUnwrap(sampleBuffer)
    }

    private func decodeInt16(_ sample: CMSampleBuffer) throws -> [Int16] {
        let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
        let length = CMBlockBufferGetDataLength(block)
        var samples = [Int16](repeating: 0, count: length / MemoryLayout<Int16>.size)
        let status = samples.withUnsafeMutableBytes { raw in
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
        }
        XCTAssertEqual(status, kCMBlockBufferNoErr)
        return samples
    }

    private func assertOutputFormat(_ sample: CMSampleBuffer) throws {
        let desc = try XCTUnwrap(CMSampleBufferGetFormatDescription(sample))
        let asbd = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(desc))
        XCTAssertEqual(asbd.pointee.mSampleRate, 48_000)
        XCTAssertEqual(asbd.pointee.mChannelsPerFrame, 2)
        XCTAssertEqual(asbd.pointee.mBitsPerChannel, 16)
        XCTAssertEqual(asbd.pointee.mFormatID, kAudioFormatLinearPCM)
    }

    func testMixesSystemAudioAndMicrophoneInto48kStereoAACSource() throws {
        let lock = NSLock()
        var emitted: [CMSampleBuffer] = []
        let mixer = StereoAudioMixer(minimumPTS: .zero, systemEnabled: true, microphoneEnabled: true, noiseSuppressionEnabled: false) { sample in
            lock.lock()
            emitted.append(sample)
            lock.unlock()
        }
        let anchor = CMTime(value: 2, timescale: 1)
        // 0.6 seconds of system audio: 48 kHz stereo float, amplitude 0.25.
        let systemChunks = 28
        let systemChunkFrames = 1024
        // 0.6 seconds of microphone: 44.1 kHz mono float, amplitude 0.50.
        let micChunks = 26
        let micChunkFrames = 1024
        for i in 0..<max(systemChunks, micChunks) {
            if i < systemChunks {
                let pts = CMTimeAdd(anchor, CMTime(value: CMTimeValue(i * systemChunkFrames), timescale: 48_000))
                let sample = try makeFloat32SampleBuffer(
                    sampleRate: 48_000, channels: 2, frames: systemChunkFrames,
                    pts: pts, amplitude: 0.25
                )
                mixer.process(sample, source: .system)
            }
            if i < micChunks {
                let pts = CMTimeAdd(anchor, CMTime(value: CMTimeValue(i * micChunkFrames), timescale: 44_100))
                let sample = try makeFloat32SampleBuffer(
                    sampleRate: 44_100, channels: 1, frames: micChunkFrames,
                    pts: pts, amplitude: 0.50
                )
                mixer.process(sample, source: .microphone)
            }
        }
        mixer.finish()

        XCTAssertGreaterThan(emitted.count, 20)
        guard let firstEmitted = emitted.first else {
            XCTFail("Mixed export produced no output")
            return
        }
        try assertOutputFormat(firstEmitted)
        XCTAssertEqual(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(emitted[0])), 2.0, accuracy: 0.001)
        let totalFrames = emitted.reduce(0) { $0 + CMSampleBufferGetNumSamples($1) }
        XCTAssertEqual(Double(totalFrames), 0.6 * 48_000, accuracy: 2_400)

        // Mid-stream sample should equal 0.25 + 0.50 = 0.75 (± resampler tolerance).
        let midSample = emitted[emitted.count / 2]
        let pcm = try decodeInt16(midSample)
        XCTAssertGreaterThan(pcm.count, 128)
        let midLeft = Double(pcm[pcm.count / 2 - 2]) / Double(Int16.max)
        let midRight = Double(pcm[pcm.count / 2 - 1]) / Double(Int16.max)
        XCTAssertEqual(midLeft, 0.75, accuracy: 0.08)
        XCTAssertEqual(midRight, 0.75, accuracy: 0.08)
    }

    func testClampsOverdrivenMixWithoutWrapping() throws {
        let lock = NSLock()
        var emitted: [CMSampleBuffer] = []
        let mixer = StereoAudioMixer(minimumPTS: .zero, systemEnabled: true, microphoneEnabled: true, noiseSuppressionEnabled: false) { sample in
            lock.lock()
            emitted.append(sample)
            lock.unlock()
        }
        for i in 0..<10 {
            let pts = CMTime(value: CMTimeValue(i * 1024), timescale: 48_000)
            let sys = try makeFloat32SampleBuffer(sampleRate: 48_000, channels: 2, frames: 1024, pts: pts, amplitude: 0.9)
            let mic = try makeFloat32SampleBuffer(sampleRate: 48_000, channels: 2, frames: 1024, pts: pts, amplitude: 0.9)
            mixer.process(sys, source: .system)
            mixer.process(mic, source: .microphone)
        }
        mixer.finish()
        guard let firstOutput = emitted.first else {
            XCTFail("Mixer produced no audio output")
            return
        }
        let pcm = try decodeInt16(firstOutput)
        let positive = pcm.filter { $0 > 0 }.map { Double($0) / Double(Int16.max) }
        let negative = pcm.filter { $0 < 0 }
        XCTAssertFalse(positive.isEmpty)
        XCTAssertTrue(negative.isEmpty, "Overdriven sum must clamp positive, not wrap negative.")
        XCTAssertEqual(positive[0], 1.0, accuracy: 0.01)
    }

    func testMicrophoneOnlyAndSystemFallbackWhenMicSilent() throws {
        // Microphone only: 44.1 kHz mono is converted to 48 kHz stereo.
        let micOutLock = NSLock()
        var micOut: [CMSampleBuffer] = []
        let micMixer = StereoAudioMixer(minimumPTS: .zero, systemEnabled: false, microphoneEnabled: true, noiseSuppressionEnabled: false) { sample in
            micOutLock.lock()
            micOut.append(sample)
            micOutLock.unlock()
        }
        for i in 0..<12 {
            let pts = CMTime(value: CMTimeValue(i * 1024), timescale: 44_100)
            let sample = try makeFloat32SampleBuffer(sampleRate: 44_100, channels: 1, frames: 1024, pts: pts, amplitude: 0.4)
            micMixer.process(sample, source: .microphone)
        }
        micMixer.finish()
        guard let firstMic = micOut.first else {
            XCTFail("Microphone-only mix produced no output")
            return
        }
        XCTAssertGreaterThan(micOut.count, 5)
        try assertOutputFormat(firstMic)
        let micFrames = micOut.reduce(0) { $0 + CMSampleBufferGetNumSamples($1) }
        XCTAssertEqual(Double(micFrames), 12.0 * 1024.0 * 48_000.0 / 44_100.0, accuracy: 2_000)

        // Microphone expected but silent: system audio must keep flowing before finish.
        let sysLock = NSLock()
        var sysOut: [CMSampleBuffer] = []
        let sysMixer = StereoAudioMixer(minimumPTS: .zero, systemEnabled: true, microphoneEnabled: true) { sample in
            sysLock.lock()
            sysOut.append(sample)
            sysLock.unlock()
        }
        for i in 0..<100 { // > 2 seconds of system audio
            let pts = CMTime(value: CMTimeValue(i * 1024), timescale: 48_000)
            let sample = try makeFloat32SampleBuffer(sampleRate: 48_000, channels: 2, frames: 1024, pts: pts, amplitude: 0.3)
            sysMixer.process(sample, source: .system)
        }
        XCTAssertGreaterThan(sysOut.count, 40, "System audio should flush even if microphone produced no samples.")
        guard let firstSys = sysOut.first else {
            XCTFail("System fallback produced no output")
            return
        }
        let sysPcm = try decodeInt16(firstSys)
        XCTAssertEqual(Double(sysPcm[0]) / Double(Int16.max), 0.3, accuracy: 0.02)
    }
}

final class RecordingWriterV21Tests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func videoSample(frame: Int, width: Int = 64, height: Int = 64) throws -> CMSampleBuffer {
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer), kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        memset(CVPixelBufferGetBaseAddress(pixelBuffer), 64, CVPixelBufferGetDataSize(pixelBuffer))
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: CMTime(value: Int64(frame), timescale: 30), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer,
            formatDescription: try XCTUnwrap(format), sampleTiming: &timing, sampleBufferOut: &sample)
        return try XCTUnwrap(sample)
    }

    private func audioSample(ptsSeconds: Double, frames: Int = 1024) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formatDesc)
        var samples = [Float](repeating: 0.2, count: frames * 2)
        let byteCount = samples.count * 4
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount,
                                           blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                           dataLength: byteCount, flags: 0, blockBufferOut: &block)
        let blockBuffer = try XCTUnwrap(block)
        samples.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: byteCount)
        }
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: blockBuffer,
            formatDescription: try XCTUnwrap(formatDesc), sampleCount: frames,
            presentationTimeStamp: CMTime(seconds: ptsSeconds, preferredTimescale: 48_000),
            packetDescriptions: nil, sampleBufferOut: &sample
        )
        return try XCTUnwrap(sample)
    }

    func testWriterMixesSystemAndMicrophoneIntoOneAACTrack() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = RecordingWriter()
        let output = directory.appendingPathComponent("studio.mov")
        try await writer.prepare(url: output, videoBitrate: 24_000_000, fps: 30,
                                 systemAudioEnabled: true, microphoneEnabled: true)
        let totalVideos = 10
        let totalAudio = 20
        let steps = max(totalVideos, totalAudio)
        for step in 0..<steps {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                writer.queue.async {
                    do {
                        if step < totalVideos {
                            try writer.append(try self.videoSample(frame: step))
                        }
                        if step < totalAudio {
                            let pts = Double(step) * 0.02
                            try writer.appendAudio(try self.audioSample(ptsSeconds: pts), source: .system)
                            try writer.appendAudio(try self.audioSample(ptsSeconds: pts), source: .microphone)
                        }
                        continuation.resume()
                    } catch { continuation.resume(throwing: error) }
                }
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        let completed = try await writer.finish()
        XCTAssertEqual(completed, output)

        let asset = AVURLAsset(url: output)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1, "System + microphone must mix into one audio track.")

        let audioTrack = try XCTUnwrap(audioTracks.first)
        let descriptions = try await audioTrack.load(.formatDescriptions)
        let desc = try XCTUnwrap(descriptions.first)
        let asbd = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(desc))
        XCTAssertEqual(asbd.pointee.mFormatID, kAudioFormatMPEG4AAC)
        XCTAssertEqual(asbd.pointee.mSampleRate, 48_000)
        XCTAssertEqual(asbd.pointee.mChannelsPerFrame, 2)
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(duration.seconds, 0.2)
    }
}

final class PhotoModeCleanlinessTests: XCTestCase {
    func testStaticScreenshotPreviewContainsNoVideoTrimOrAudioControls() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        let previewURL = repoRoot.appendingPathComponent("XGlassShot/CapturePreviewView.swift")
        let source = try String(contentsOf: previewURL, encoding: .utf8)

        // RecordingBarView is gated behind overlayManager.isRecording.
        XCTAssertTrue(source.contains("if overlayManager.isRecording {\n                        RecordingBarView(") ||
                      source.contains("if overlayManager.isRecording {\n                        RecordingBarView") ||
                      (source.contains("if overlayManager.isRecording") && source.contains("RecordingBarView(palette: palette)")))

        // Extract previewImage(...) implementation and ensure no video/trim/audio controls inside.
        let marker = "private func previewImage(_ image: NSImage, palette: StudioPalette)"
        let start = try XCTUnwrap(source.range(of: marker))
        let remainder = source[start.lowerBound...]
        let nextFunc = try XCTUnwrap(remainder.range(of: "// MARK: - Collapsible Post-Capture Annotation Toolbar"))
        let imagePreviewBody = String(remainder[start.lowerBound..<nextFunc.lowerBound])
        for forbidden in ["VideoStudioBar", "RecordingBarView", "TrimRangeSlider", "mic.fill", "speaker.wave"] {
            XCTAssertFalse(imagePreviewBody.contains(forbidden), "Photo mode preview must not contain \(forbidden)")
        }

        // VideoStudioBar is instantiated only by the video preview card, never the image path.
        let occurrences = source.components(separatedBy: "VideoStudioBar(").count - 1
        XCTAssertEqual(occurrences, 1)
        XCTAssertNotNil(source.range(of: "if isVideo, let url = displayedURL"))
    }

    func testCaptureSessionIdlePhotoDoesNotShowRecordingBar() {
        var session = CaptureSession()
        XCTAssertEqual(session.phase, .idle)
        XCTAssertFalse(session.phase == .recording)
        XCTAssertTrue(session.begin(.screenshot(.none)))
        XCTAssertNotEqual(session.phase, .recording)
    }
}

final class RecordingV21SyncTests: XCTestCase {
    func testSharedRecordingSourcesMatchBetweenAppAndCLI() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        for name in ["RecordingSpec.swift", "StereoAudioMixer.swift", "MicrophoneCaptureEngine.swift"] {
            let app = try Data(contentsOf: repoRoot.appendingPathComponent("XGlassShot/\(name)"))
            let cli = try Data(contentsOf: repoRoot.appendingPathComponent("xglassshot-cli/Sources/Support/\(name)"))
            XCTAssertEqual(app, cli, "\(name) must stay identical between App and CLI.")
        }
    }
}

// MARK: - v2.1.1 Apple native mic noise suppression DSP tests

final class MicNoiseSuppressionV211Tests: XCTestCase {
    private func sine(frequency: Double, amplitude: Float, seconds: Double, sampleRate: Double = 48_000) -> [Float] {
        let count = Int(seconds * sampleRate)
        return (0..<count).map { index in
            amplitude * Float(sin(2.0 * Double.pi * frequency * Double(index) / sampleRate))
        }
    }

    private func rms(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        let sum = samples.reduce(0.0) { $0 + Double($1) * Double($1) }
        return sqrt(sum / Double(samples.count))
    }

    private func gainDB(input: [Float], output: [Float], skip: Int) -> Double {
        let inRMS = rms(Array(input.dropFirst(skip)))
        let outRMS = rms(Array(output.dropFirst(skip)))
        return 20.0 * log10(max(outRMS, 1e-12) / max(inRMS, 1e-12))
    }

    func testHighPassAttenuates40HzRumbleMoreThan12dBAndPreserves1kHzWithin1dB() {
        // 40 Hz Mac fan rumble / AC hum must drop by > 12 dB.
        let rumble = sine(frequency: 40, amplitude: 0.5, seconds: 0.8)
        var rumbleFilter = BiquadHighPassFilter(cutoffHz: 80, sampleRate: 48_000)
        let filteredRumble = rumble.map { rumbleFilter.process($0) }
        let rumbleGain = gainDB(input: rumble, output: filteredRumble, skip: 4_800)
        XCTAssertLessThanOrEqual(rumbleGain, -12.0, "40 Hz rumble should be attenuated by >12 dB, got \(rumbleGain) dB")

        // 1 kHz speech band must stay within < 1 dB (effectively transparent).
        let speechTone = sine(frequency: 1_000, amplitude: 0.5, seconds: 0.5)
        var speechFilter = BiquadHighPassFilter(cutoffHz: 80, sampleRate: 48_000)
        let filteredSpeech = speechTone.map { speechFilter.process($0) }
        let speechGain = gainDB(input: speechTone, output: filteredSpeech, skip: 4_800)
        XCTAssertLessThan(abs(speechGain), 1.0, "1 kHz speech should be preserved within <1 dB, got \(speechGain) dB")
    }

    func testSoftNoiseGateAttenuatesQuietRoomFloorAndPassesSpeechTransparently() {
        // -55 dBFS quiet room floor should be pulled down toward the speech floor.
        let quietAmplitude = Float(pow(10.0, -55.0 / 20.0))
        let roomFloor = sine(frequency: 1_000, amplitude: quietAmplitude, seconds: 0.8)
        var quietGate = SoftNoiseGate()
        let quietOutput = roomFloor.map { quietGate.process($0) }
        let quietGain = gainDB(input: roomFloor, output: quietOutput, skip: 7_200)
        XCTAssertLessThanOrEqual(quietGain, -15.0, "Quiet room floor should be attenuated softly, got \(quietGain) dB")

        // -15 dBFS normal speech must pass transparently (unity gain).
        let speechAmplitude = Float(pow(10.0, -15.0 / 20.0))
        let speech = sine(frequency: 1_000, amplitude: speechAmplitude, seconds: 0.8)
        var speechGate = SoftNoiseGate()
        let speechOutput = speech.map { speechGate.process($0) }
        let speechGain = gainDB(input: speech, output: speechOutput, skip: 7_200)
        XCTAssertLessThan(abs(speechGain), 0.5, "Normal speech should pass transparently, got \(speechGain) dB")
    }

    func testSystemAudioChannelRemainsBitCleanWithMicSuppressionEnabled() throws {
        let lock = NSLock()
        var emitted: [CMSampleBuffer] = []
        let mixer = StereoAudioMixer(
            minimumPTS: .zero,
            systemEnabled: true,
            microphoneEnabled: true,
            noiseSuppressionEnabled: true
        ) { sample in
            lock.lock()
            emitted.append(sample)
            lock.unlock()
        }
        // Feed only digital system audio (constant 0.25 amplitude). No mic samples.
        for i in 0..<10 {
            let pts = CMTime(value: CMTimeValue(i * 1024), timescale: 48_000)
            let sys = try makeFloat32Buffer(sampleRate: 48_000, channels: 2, frames: 1024, pts: pts, amplitude: 0.25)
            mixer.process(sys, source: .system)
        }
        mixer.finish()
        XCTAssertFalse(emitted.isEmpty)
        let expected = Int16((0.25 * Float(Int16.max)).rounded())
        for sample in emitted {
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var pcm = [Int16](repeating: 0, count: length / MemoryLayout<Int16>.size)
            pcm.withUnsafeMutableBytes { raw in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
            }
            XCTAssertFalse(pcm.isEmpty)
            XCTAssertTrue(pcm.allSatisfy { $0 == expected },
                          "System audio must remain bit-clean and unaffected by mic noise processing.")
        }
    }

    func testMixerAppliesHighPassToMicRumbleButNotRawMicMode() throws {
        func runMixer(suppression: Bool) throws -> (rmsSuppressed: Double, rmsRaw: Double) {
            let lock = NSLock()
            var emitted: [CMSampleBuffer] = []
            let mixer = StereoAudioMixer(
                minimumPTS: .zero,
                systemEnabled: false,
                microphoneEnabled: true,
                noiseSuppressionEnabled: suppression
            ) { sample in
                lock.lock()
                emitted.append(sample)
                lock.unlock()
            }
            let amplitude: Float = 0.5
            let frequency = 40.0
            let sampleRate = 48_000.0
            let totalFrames = 24_000 // 0.5s
            var frame = 0
            while frame < totalFrames {
                let frames = min(1024, totalFrames - frame)
                let samples = (0..<(frames * 2)).map { index -> Float in
                    let sampleIndex = frame + index / 2
                    return amplitude * Float(sin(2.0 * Double.pi * frequency * Double(sampleIndex) / sampleRate))
                }
                var asbd = AudioStreamBasicDescription(
                    mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
                    mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                    mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
                    mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
                )
                var formatDesc: CMAudioFormatDescription?
                CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                               magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formatDesc)
                let byteCount = samples.count * MemoryLayout<Float>.size
                var block: CMBlockBuffer?
                CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount,
                                                   blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                                   dataLength: byteCount, flags: 0, blockBufferOut: &block)
                let blockBuffer = try XCTUnwrap(block)
                samples.withUnsafeBytes { raw in
                    _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: byteCount)
                }
                var sampleBuffer: CMSampleBuffer?
                CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                    allocator: kCFAllocatorDefault, dataBuffer: blockBuffer,
                    formatDescription: try XCTUnwrap(formatDesc), sampleCount: frames,
                    presentationTimeStamp: CMTime(value: CMTimeValue(frame), timescale: 48_000),
                    packetDescriptions: nil, sampleBufferOut: &sampleBuffer
                )
                mixer.process(try XCTUnwrap(sampleBuffer), source: .microphone)
                frame += frames
            }
            mixer.finish()
            // Measure steady-state RMS from the second half of emitted buffers.
            let tail = Array(emitted.suffix(max(2, emitted.count / 2)))
            var squared = 0.0
            var count = 0
            for sample in tail {
                let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
                let length = CMBlockBufferGetDataLength(block)
                var pcm = [Int16](repeating: 0, count: length / MemoryLayout<Int16>.size)
                pcm.withUnsafeMutableBytes { raw in
                    _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
                }
                for value in pcm {
                    let normalized = Double(value) / Double(Int16.max)
                    squared += normalized * normalized
                    count += 1
                }
            }
            return (sqrt(squared / Double(max(count, 1))), 0)
        }
        let suppressed = try runMixer(suppression: true).rmsSuppressed
        let raw = try runMixer(suppression: false).rmsSuppressed
        XCTAssertGreaterThan(raw, 0.3, "Raw mic 40 Hz signal should pass at ~0.35 RMS.")
        let attenuation = 20.0 * log10(max(suppressed, 1e-9) / max(raw, 1e-9))
        XCTAssertLessThanOrEqual(attenuation, -12.0, "Suppressed mic 40 Hz rumble should drop >12 dB, got \(attenuation) dB")
    }

    private func makeFloat32Buffer(
        sampleRate: Double, channels: Int, frames: Int, pts: CMTime, amplitude: Float
    ) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(4 * channels), mFramesPerPacket: 1, mBytesPerFrame: UInt32(4 * channels),
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formatDesc)
        let samples = [Float](repeating: amplitude, count: frames * channels)
        let byteCount = samples.count * MemoryLayout<Float>.size
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount,
                                           blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
                                           dataLength: byteCount, flags: 0, blockBufferOut: &block)
        let blockBuffer = try XCTUnwrap(block)
        samples.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: byteCount)
        }
        var sampleBuffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: blockBuffer,
            formatDescription: try XCTUnwrap(formatDesc), sampleCount: frames,
            presentationTimeStamp: pts, packetDescriptions: nil, sampleBufferOut: &sampleBuffer
        )
        return try XCTUnwrap(sampleBuffer)
    }
}
