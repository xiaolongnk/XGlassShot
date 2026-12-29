import XCTest
import AVFoundation
import CoreGraphics
import CoreMedia
@testable import xglassshot

final class CLIV21FlagAndSpecTests: XCTestCase {

    func testRecordParses1080pMicAndDualAppRegion() throws {
        let command = try RecordCommand.parse([
            "--screen", "0",
            "--region", "0,120,1440,900",
            "--quality", "1080p",
            "--mic",
            "--audio",
            "--no-cursor",
            "--fps", "60",
            "--duration", "8",
            "--output", "/tmp/dual-app.mp4"
        ])
        XCTAssertEqual(command.region, "0,120,1440,900")
        XCTAssertEqual(command.quality, "1080p")
        XCTAssertTrue(command.mic)
        XCTAssertTrue(command.audio)
        XCTAssertTrue(command.noCursor)
        XCTAssertEqual(command.fps, 60)
        XCTAssertEqual(command.duration, 8)
    }

    func testRecordDefaultsTo4K60WithNoMic() throws {
        let command = try RecordCommand.parse(["--app", "ReadOwl"])
        XCTAssertEqual(command.quality, "4k")
        XCTAssertEqual(command.fps, 60)
        XCTAssertFalse(command.mic)
        XCTAssertFalse(command.audio)
        XCTAssertFalse(command.noCursor)
    }

    func testRecordStartAndDaemonParseMicAndQuality() throws {
        let start = try RecordStart.parse(["--quality", "1080p", "--mic", "--audio", "--fps", "30", "--region", "0,0,1280,800"])
        XCTAssertEqual(start.quality, "1080p")
        XCTAssertTrue(start.mic)
        XCTAssertTrue(start.audio)
        XCTAssertEqual(start.fps, 30)
        XCTAssertEqual(start.region, "0,0,1280,800")

        let daemon = try RecordDaemon.parse(["--output", "/tmp/out.mov", "--quality", "4k", "--mic", "--region", "10,10,800,600"])
        XCTAssertEqual(daemon.quality, "4k")
        XCTAssertTrue(daemon.mic)
        XCTAssertEqual(daemon.region, "10,10,800,600")
    }

    func testPixelQualityParsingAndRecordingTiers() {
        XCTAssertEqual(PixelQuality(cliValue: "4k"), .ultra4k)
        XCTAssertEqual(PixelQuality(cliValue: "1080p"), .hd1080)
        XCTAssertEqual(PixelQuality(cliValue: "1080"), .hd1080)
        XCTAssertEqual(PixelQuality(cliValue: "fullhd"), .hd1080)
        XCTAssertEqual(PixelQuality(cliValue: "2160p"), .ultra4k)
        // Legacy aliases remain accepted.
        XCTAssertEqual(PixelQuality(cliValue: "high"), .high)
        XCTAssertEqual(PixelQuality(cliValue: "low"), .low)
        XCTAssertNil(PixelQuality(cliValue: "8k"))

        XCTAssertEqual(PixelQuality.ultra4k.recordingTier, .ultra4k)
        XCTAssertEqual(PixelQuality.hd1080.recordingTier, .hd1080)
        XCTAssertEqual(PixelQuality.high.recordingTier, .ultra4k)
        XCTAssertEqual(PixelQuality.low.recordingTier, .hd1080)
    }

    func testTrue2xRetinaAndBitrateEnvelopesInCLI() {
        let full4k = RecordingSpec.targetPixelSize(
            logicalSize: CGSize(width: 2560, height: 1440),
            backingScale: 2,
            tier: .ultra4k
        )
        XCTAssertEqual(full4k, CGSize(width: 3840, height: 2160))

        let dualApp = RecordingSpec.targetPixelSize(
            logicalSize: CGSize(width: 1440, height: 900),
            backingScale: 2,
            tier: .ultra4k
        )
        XCTAssertEqual(dualApp, CGSize(width: 2880, height: 1800))

        let hd = RecordingSpec.targetPixelSize(
            logicalSize: CGSize(width: 1440, height: 900),
            backingScale: 2,
            tier: .hd1080
        )
        XCTAssertEqual(hd, CGSize(width: 1728, height: 1080))

        for fps in [30, 60] {
            let b4k = RecordingSpec.videoBitrate(pixelSize: CGSize(width: 3840, height: 2160), fps: fps, tier: .ultra4k)
            XCTAssertGreaterThanOrEqual(b4k, 24_000_000)
            XCTAssertLessThanOrEqual(b4k, 35_000_000)
            let bhd = RecordingSpec.videoBitrate(pixelSize: CGSize(width: 1920, height: 1080), fps: fps, tier: .hd1080)
            XCTAssertGreaterThanOrEqual(bhd, 12_000_000)
            XCTAssertLessThanOrEqual(bhd, 16_000_000)
        }
    }

    func testCapabilitiesAdvertiseV21MicQualityAndRegion() throws {
        let data = Data(CapabilitiesCommand.jsonString().utf8)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let commands = try XCTUnwrap(root["commands"] as? [[String: Any]])
        let byName = Dictionary(uniqueKeysWithValues: commands.compactMap { command -> (String, [String: Any])? in
            guard let name = command["name"] as? String else { return nil }
            return (name, command)
        })
        let recordOptions = Set(try XCTUnwrap(byName["record"]?["options"] as? [String]))
        for option in ["--quality", "--mic", "--audio", "--region", "--no-cursor", "--fps"] {
            XCTAssertTrue(recordOptions.contains(option), "record missing \(option)")
        }
        let recordResults = Set(try XCTUnwrap(byName["record"]?["result"] as? [String]))
        for field in ["mic", "quality", "width", "height"] {
            XCTAssertTrue(recordResults.contains(field), "record result missing \(field)")
        }
        let startOptions = Set(try XCTUnwrap(byName["record start"]?["options"] as? [String]))
        XCTAssertTrue(startOptions.contains("--mic"))
        let notes = (root["notes"] as? [String] ?? []).joined(separator: "\n")
        XCTAssertTrue(notes.contains("24–35 Mbps"))
        XCTAssertTrue(notes.contains("12–16 Mbps"))
        XCTAssertTrue(notes.contains("3840×2160"))
        XCTAssertTrue(notes.contains("--mic"))
        XCTAssertTrue(notes.contains("two apps side by side"))
    }
}

final class CLIStereoMixerTests: XCTestCase {
    private func makeFloat32SampleBuffer(
        sampleRate: Double, channels: Int, frames: Int, pts: CMTime, amplitude: Float
    ) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(4 * channels), mFramesPerPacket: 1, mBytesPerFrame: UInt32(4 * channels),
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 32, mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0,
            layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formatDesc), noErr)
        let format = try XCTUnwrap(formatDesc)
        var samples = [Float](repeating: amplitude, count: frames * channels)
        let byteCount = samples.count * 4
        var block: CMBlockBuffer?
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
            dataLength: byteCount, flags: 0, blockBufferOut: &block), kCMBlockBufferNoErr)
        let blockBuffer = try XCTUnwrap(block)
        samples.withUnsafeBytes { raw in
            _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: byteCount)
        }
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer, formatDescription: format, sampleCount: frames,
            presentationTimeStamp: pts, packetDescriptions: nil, sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }

    func testCLIMixerCombinesSystemAndMicInto48kStereoLPCM() throws {
        let lock = NSLock()
        var outputs: [CMSampleBuffer] = []
        let mixer = StereoAudioMixer(minimumPTS: .zero, systemEnabled: true, microphoneEnabled: true, noiseSuppressionEnabled: false) { sample in
            lock.lock(); outputs.append(sample); lock.unlock()
        }
        for i in 0..<14 {
            let sysPTS = CMTime(value: CMTimeValue(i * 1024), timescale: 48_000)
            let sys = try makeFloat32SampleBuffer(sampleRate: 48_000, channels: 2, frames: 1024, pts: sysPTS, amplitude: 0.2)
            mixer.process(sys, source: .system)
            let micPTS = CMTime(value: CMTimeValue(i * 1024), timescale: 44_100)
            let mic = try makeFloat32SampleBuffer(sampleRate: 44_100, channels: 1, frames: 1024, pts: micPTS, amplitude: 0.4)
            mixer.process(mic, source: .microphone)
        }
        mixer.finish()
        guard let first = outputs.first else { XCTFail("No mixed output"); return }
        let desc = try XCTUnwrap(CMSampleBufferGetFormatDescription(first))
        let asbd = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(desc))
        XCTAssertEqual(asbd.pointee.mSampleRate, 48_000)
        XCTAssertEqual(asbd.pointee.mChannelsPerFrame, 2)
        XCTAssertEqual(asbd.pointee.mBitsPerChannel, 16)
        XCTAssertGreaterThan(outputs.count, 5)
        let totalFrames = outputs.reduce(0) { $0 + CMSampleBufferGetNumSamples($1) }
        XCTAssertEqual(Double(totalFrames), 14.0 * 1024.0, accuracy: 2_500)

        let mid = outputs[outputs.count / 2]
        let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(mid))
        let length = CMBlockBufferGetDataLength(block)
        var pcm = [Int16](repeating: 0, count: length / 2)
        pcm.withUnsafeMutableBytes { raw in
            _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
        }
        let amplitude = Double(pcm[pcm.count / 2 - 2]) / Double(Int16.max)
        XCTAssertEqual(amplitude, 0.6, accuracy: 0.08)
    }

    func testSharedRecordingSourcesMatchApp() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for name in ["RecordingSpec.swift", "StereoAudioMixer.swift", "MicrophoneCaptureEngine.swift"] {
            let app = try Data(contentsOf: repoRoot.appendingPathComponent("XGlassShot/\(name)"))
            let cli = try Data(contentsOf: repoRoot.appendingPathComponent("xglassshot-cli/Sources/Support/\(name)"))
            XCTAssertEqual(app, cli, "\(name) must stay identical between App and CLI.")
        }
    }
}

// MARK: - v2.1.1 Apple native mic noise suppression CLI tests

final class CLIV211MicNoiseSuppressionTests: XCTestCase {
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

    func testHighPass80HzAttenuates40HzAndPreserves1kHz() {
        let rumble = sine(frequency: 40, amplitude: 0.5, seconds: 0.8)
        var rumbleFilter = BiquadHighPassFilter(cutoffHz: 80, sampleRate: 48_000)
        let filteredRumble = rumble.map { rumbleFilter.process($0) }
        XCTAssertLessThanOrEqual(gainDB(input: rumble, output: filteredRumble, skip: 4_800), -12.0)

        let speech = sine(frequency: 1_000, amplitude: 0.5, seconds: 0.5)
        var speechFilter = BiquadHighPassFilter(cutoffHz: 80, sampleRate: 48_000)
        let filteredSpeech = speech.map { speechFilter.process($0) }
        XCTAssertLessThan(abs(gainDB(input: speech, output: filteredSpeech, skip: 4_800)), 1.0)
    }

    func testSoftNoiseGateAttenuatesRoomFloorAndPassesSpeech() {
        let quiet = sine(frequency: 1_000, amplitude: Float(pow(10.0, -55.0 / 20.0)), seconds: 0.8)
        var quietGate = SoftNoiseGate()
        let quietOutput = quiet.map { quietGate.process($0) }
        XCTAssertLessThanOrEqual(gainDB(input: quiet, output: quietOutput, skip: 7_200), -15.0)

        let speech = sine(frequency: 1_000, amplitude: Float(pow(10.0, -15.0 / 20.0)), seconds: 0.8)
        var speechGate = SoftNoiseGate()
        let speechOutput = speech.map { speechGate.process($0) }
        XCTAssertLessThan(abs(gainDB(input: speech, output: speechOutput, skip: 7_200)), 0.5)
    }

    func testSystemAudioRemainsBitCleanWhenMicSuppressionEnabled() throws {
        let lock = NSLock()
        var outputs: [CMSampleBuffer] = []
        let mixer = StereoAudioMixer(
            minimumPTS: .zero,
            systemEnabled: true,
            microphoneEnabled: true,
            noiseSuppressionEnabled: true
        ) { sample in
            lock.lock(); outputs.append(sample); lock.unlock()
        }
        for i in 0..<8 {
            let pts = CMTime(value: CMTimeValue(i * 1024), timescale: 48_000)
            let sys = try makeStereoFloatBuffer(frames: 1024, pts: pts, amplitude: 0.25)
            mixer.process(sys, source: .system)
        }
        mixer.finish()
        XCTAssertFalse(outputs.isEmpty)
        let expected = Int16((0.25 * Float(Int16.max)).rounded())
        for sample in outputs {
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var pcm = [Int16](repeating: 0, count: length / MemoryLayout<Int16>.size)
            pcm.withUnsafeMutableBytes { raw in
                _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: raw.baseAddress!)
            }
            XCTAssertFalse(pcm.isEmpty)
            XCTAssertTrue(pcm.allSatisfy { $0 == expected })
        }
    }

    func testRecordFlagsForRawMicOptOutAndCapabilities() throws {
        let defaultMic = try RecordCommand.parse(["--app", "ReadOwl", "--mic"])
        XCTAssertTrue(defaultMic.mic)
        XCTAssertFalse(defaultMic.rawMic, "Noise suppression must be ON by default with --mic.")

        let rawMic = try RecordCommand.parse(["--app", "ReadOwl", "--mic", "--raw-mic"])
        XCTAssertTrue(rawMic.mic)
        XCTAssertTrue(rawMic.rawMic)

        let startRaw = try RecordStart.parse(["--mic", "--raw-mic", "--quality", "4k"])
        XCTAssertTrue(startRaw.mic)
        XCTAssertTrue(startRaw.rawMic)

        let daemonRaw = try RecordDaemon.parse(["--output", "/tmp/out.mov", "--mic", "--raw-mic"])
        XCTAssertTrue(daemonRaw.mic)
        XCTAssertTrue(daemonRaw.rawMic)

        let data = Data(CapabilitiesCommand.jsonString().utf8)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let commands = try XCTUnwrap(root["commands"] as? [[String: Any]])
        let record = try XCTUnwrap(commands.first { ($0["name"] as? String) == "record" })
        let options = Set(try XCTUnwrap(record["options"] as? [String]))
        XCTAssertTrue(options.contains("--raw-mic"))
        let results = Set(try XCTUnwrap(record["result"] as? [String]))
        XCTAssertTrue(results.contains("mic_noise_suppression"))
        let notes = (root["notes"] as? [String] ?? []).joined(separator: "\n")
        XCTAssertTrue(notes.contains("voice processing"))
        XCTAssertTrue(notes.contains("echo cancellation"))
        XCTAssertTrue(notes.contains("80 Hz"))
        XCTAssertTrue(notes.contains("--raw-mic"))
    }

    private func makeStereoFloatBuffer(frames: Int, pts: CMTime, amplitude: Float) throws -> CMSampleBuffer {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil,
                                       magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &formatDesc)
        let samples = [Float](repeating: amplitude, count: frames * 2)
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
