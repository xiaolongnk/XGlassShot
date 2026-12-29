import AVFoundation
import CoreMedia
import Foundation

nonisolated enum AudioSampleSource: Sendable {
    case system
    case microphone
}

// MARK: - Microphone-only noise suppression DSP (pure Swift)

/// Second-order biquad high-pass filter (default 80 Hz, Q = 0.5 critically
/// damped) that strips Mac fan rumble, AC hum and desk vibration below speech.
nonisolated struct BiquadHighPassFilter: Sendable {
    private let b0: Float
    private let b1: Float
    private let b2: Float
    private let a1: Float
    private let a2: Float
    private var z1: Float = 0
    private var z2: Float = 0

    init(
        cutoffHz: Double = 80,
        sampleRate: Double = RecordingSpec.audioSampleRate,
        q: Double = 0.5
    ) {
        let safeRate = max(sampleRate, 8_000)
        let safeCutoff = min(max(cutoffHz, 10), safeRate * 0.45)
        let omega = 2.0 * Double.pi * safeCutoff / safeRate
        let cosOmega = cos(omega)
        let alpha = sin(omega) / (2.0 * max(q, 0.1))
        let a0 = 1.0 + alpha
        self.b0 = Float(((1.0 + cosOmega) / 2.0) / a0)
        self.b1 = Float((-(1.0 + cosOmega)) / a0)
        self.b2 = Float(((1.0 + cosOmega) / 2.0) / a0)
        self.a1 = Float((-2.0 * cosOmega) / a0)
        self.a2 = Float((1.0 - alpha) / a0)
    }

    mutating func process(_ input: Float) -> Float {
        let output = b0 * input + z1
        z1 = b1 * input - a1 * output + z2
        z2 = b2 * input - a2 * output
        return output
    }

    mutating func reset() {
        z1 = 0
        z2 = 0
    }
}

/// Gentle speech-floor noise gate: attenuates room hiss below the speech band
/// smoothly toward `floorGainDB` while passing normal speech transparently
/// (unity gain). Envelope has a fast attack and slow release to avoid pumping.
nonisolated struct SoftNoiseGate: Sendable {
    let thresholdDB: Double
    let floorGainDB: Double
    private let lowThresholdLinear: Float
    private let highThresholdLinear: Float
    private let floorGain: Float
    private let attackCoef: Float
    private let releaseCoef: Float
    private var envelope: Float = 0
    private var gain: Float = 1

    init(
        thresholdDB: Double = -45,
        floorGainDB: Double = -24,
        sampleRate: Double = RecordingSpec.audioSampleRate,
        attackMs: Double = 5,
        releaseMs: Double = 120
    ) {
        self.thresholdDB = thresholdDB
        self.floorGainDB = floorGainDB
        let lowDB = thresholdDB - 6.0
        let highDB = thresholdDB + 6.0
        let lowLinear = Float(pow(10.0, lowDB / 20.0))
        let highLinear = Float(pow(10.0, highDB / 20.0))
        self.lowThresholdLinear = lowLinear
        self.highThresholdLinear = highLinear
        self.floorGain = Float(pow(10.0, floorGainDB / 20.0))
        let rate = max(sampleRate, 8_000)
        self.attackCoef = Float(1.0 - exp(-1.0 / (rate * max(attackMs, 0.1) / 1000.0)))
        self.releaseCoef = Float(1.0 - exp(-1.0 / (rate * max(releaseMs, 1.0) / 1000.0)))
    }

    mutating func process(left: Float, right: Float) -> (Float, Float) {
        let peak = max(abs(left), abs(right))
        let coefficient = peak > envelope ? attackCoef : releaseCoef
        envelope += (peak - envelope) * coefficient
        let level = max(envelope, 1e-9)
        let target: Float
        if level <= lowThresholdLinear {
            target = floorGain
        } else if level >= highThresholdLinear {
            target = 1
        } else {
            let t = (log(level) - log(lowThresholdLinear)) / max(log(highThresholdLinear) - log(lowThresholdLinear), 1e-6)
            let smooth = t * t * (3 - 2 * t)
            target = floorGain + (1 - floorGain) * smooth
        }
        gain = target
        return (left * gain, right * gain)
    }

    /// Mono convenience used by unit tests and single-channel processing.
    mutating func process(_ sample: Float) -> Float {
        process(left: sample, right: sample).0
    }

    mutating func reset() {
        envelope = 0
        gain = 1
    }

    var currentGain: Float { gain }
}

/// Mixes ScreenCaptureKit system audio and microphone PCM sample buffers into
/// one clean 48 kHz stereo float timeline and emits 16-bit LPCM CMSampleBuffers
/// for an AAC 48 kHz stereo 192 kbps AVAssetWriterInput. Pure Apple frameworks.
nonisolated final class StereoAudioMixer: @unchecked Sendable {
    typealias OutputHandler = @Sendable (CMSampleBuffer) -> Void

    static let sampleRate: Double = RecordingSpec.audioSampleRate
    static let channelCount: AVAudioChannelCount = AVAudioChannelCount(RecordingSpec.audioChannelCount)
    static let bitrate: Int = RecordingSpec.audioBitrate
    static let chunkFrames: Int64 = 512

    static let targetFormat: AVAudioFormat = {
        AVAudioFormat(commonFormat: .pcmFormatFloat32,
                      sampleRate: sampleRate,
                      channels: channelCount,
                      interleaved: false)!
    }()

    static let lpcm16FormatDescription: CMAudioFormatDescription? = {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(RecordingSpec.audioBytesPerFrame),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(RecordingSpec.audioBytesPerFrame),
            mChannelsPerFrame: UInt32(channelCount),
            mBitsPerChannel: UInt32(RecordingSpec.audioBitsPerChannel),
            mReserved: 0
        )
        var description: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &description
        )
        return status == noErr ? description : nil
    }()

    private let lock = NSLock()
    private let output: OutputHandler
    private let systemEnabled: Bool
    private let microphoneEnabled: Bool
    private let microphoneNoiseSuppression: Bool
    private let minimumPTS: CMTime

    // Microphone-only DSP state (system audio never passes through this).
    private var micHighPassLeft = BiquadHighPassFilter(cutoffHz: 80)
    private var micHighPassRight = BiquadHighPassFilter(cutoffHz: 80)
    private var micNoiseGate = SoftNoiseGate()

    private var anchorPTS: CMTime?
    private var converters: [AudioSampleSource: AVAudioConverter] = [:]
    private var sourceFormats: [AudioSampleSource: AVAudioFormat] = [:]

    private var left: [Float] = []
    private var right: [Float] = []
    private var originFrame: Int64 = 0
    private var nextEmitFrame: Int64 = 0
    private var totalFrames: Int64 = 0
    private var latestBySource: [AudioSampleSource: Int64] = [:]
    private var sampleCountBySource: [AudioSampleSource: Int] = [:]
    private var finished = false

    private(set) var emittedFrameCount: Int64 = 0

    init(
        minimumPTS: CMTime,
        systemEnabled: Bool,
        microphoneEnabled: Bool,
        noiseSuppressionEnabled: Bool = true,
        output: @escaping OutputHandler
    ) {
        self.minimumPTS = minimumPTS
        self.systemEnabled = systemEnabled
        self.microphoneEnabled = microphoneEnabled
        self.microphoneNoiseSuppression = noiseSuppressionEnabled
        self.output = output
    }

    func process(_ sample: CMSampleBuffer, source: AudioSampleSource) {
        lock.lock()
        defer { lock.unlock() }
        guard !finished,
              CMSampleBufferIsValid(sample),
              CMSampleBufferGetNumSamples(sample) > 0,
              let formatDescription = CMSampleBufferGetFormatDescription(sample),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription),
              let sourceFormat = AVAudioFormat(streamDescription: streamDescription) else {
            return
        }
        let sampleCount = CMSampleBufferGetNumSamples(sample)
        guard let sourceBuffer = Self.copyPCMBuffer(from: sample, format: sourceFormat, frames: sampleCount) else {
            return
        }
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        let effectivePTS: CMTime
        if pts.isValid && pts.isNumeric {
            effectivePTS = pts
        } else if let anchorPTS {
            effectivePTS = anchorPTS
        } else {
            effectivePTS = minimumPTS.isValid ? minimumPTS : .zero
        }
        if anchorPTS == nil {
            if minimumPTS.isValid && CMTimeCompare(minimumPTS, effectivePTS) > 0 {
                anchorPTS = minimumPTS
            } else {
                anchorPTS = effectivePTS
            }
        }
        guard let anchorPTS else { return }

        guard let converted = convert(sourceBuffer, sourceFormat: sourceFormat, source: source) else {
            return
        }
        let frames = Int(converted.frameLength)
        guard frames > 0,
              let channels = converted.floatChannelData else { return }

        let relative = CMTimeGetSeconds(CMTimeSubtract(effectivePTS, anchorPTS))
        guard relative.isFinite else { return }
        let startFrame = Int64((relative * Self.sampleRate).rounded())
        let skip = startFrame < 0 ? min(Int64(frames), -startFrame) : 0
        let writeStart = max(0, startFrame)
        let writeCount = Int64(frames) - skip
        guard writeCount > 0 else { return }

        let leftChannel = channels[0]
        let rightChannel = converted.format.channelCount > 1 ? channels[1] : channels[0]
        if source == .microphone && microphoneNoiseSuppression {
            // Strip fan rumble/AC hum (80 Hz high-pass) and room hiss (soft
            // speech-floor gate) strictly on the microphone before mixing.
            for i in 0..<frames {
                let filteredLeft = micHighPassLeft.process(leftChannel[i])
                let filteredRight = micHighPassRight.process(rightChannel[i])
                let gated = micNoiseGate.process(left: filteredLeft, right: filteredRight)
                leftChannel[i] = gated.0
                rightChannel[i] = gated.1
            }
        }

        ensureCapacity(upTo: writeStart + writeCount)
        for i in 0..<Int(writeCount) {
            let sourceIndex = Int(skip) + i
            let targetIndex = Int(writeStart + Int64(i) - originFrame)
            guard targetIndex >= 0, targetIndex < left.count else { continue }
            left[targetIndex] += leftChannel[sourceIndex]
            right[targetIndex] += rightChannel[sourceIndex]
        }
        let endFrame = writeStart + writeCount
        latestBySource[source] = max(latestBySource[source] ?? endFrame, endFrame)
        totalFrames = max(totalFrames, endFrame)
        sampleCountBySource[source, default: 0] += frames
        emitReadyChunks()
    }

    func finish() {
        lock.lock()
        defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        while nextEmitFrame < totalFrames {
            let remaining = totalFrames - nextEmitFrame
            let count = Int(min(Self.chunkFrames, remaining))
            guard count > 0 else { break }
            emitChunk(startFrame: nextEmitFrame, frameCount: count)
            nextEmitFrame += Int64(count)
        }
    }

    // MARK: - Conversion

    private func convert(_ buffer: AVAudioPCMBuffer, sourceFormat: AVAudioFormat, source: AudioSampleSource) -> AVAudioPCMBuffer? {
        if sourceFormats[source] != sourceFormat {
            sourceFormats[source] = sourceFormat
            converters[source] = AVAudioConverter(from: sourceFormat, to: Self.targetFormat)
        }
        guard let converter = converters[source] else { return nil }
        let ratio = Self.targetFormat.sampleRate / max(sourceFormat.sampleRate, 1)
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.targetFormat, frameCapacity: capacity) else {
            return nil
        }
        let box = ConverterInputBox(buffer: buffer)
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if box.consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            box.consumed = true
            outStatus.pointee = .haveData
            return box.buffer
        }
        if status == .error || conversionError != nil {
            return nil
        }
        guard output.frameLength > 0 else { return nil }
        return output
    }

    // MARK: - Timeline & emission

    private func ensureCapacity(upTo frame: Int64) {
        let needed = Int(max(0, frame - originFrame))
        if needed > left.count {
            let delta = needed - left.count
            left.append(contentsOf: [Float](repeating: 0, count: delta))
            right.append(contentsOf: [Float](repeating: 0, count: delta))
        }
    }

    private func emitReadyChunks() {
        let chunk = Self.chunkFrames
        let flushLimit: Int64
        let systemLatest = latestBySource[.system]
        let micLatest = latestBySource[.microphone]
        let bothExpected = systemEnabled && microphoneEnabled
        if bothExpected {
            if let systemLatest, let micLatest {
                flushLimit = min(systemLatest, micLatest) - chunk
            } else if let systemLatest, sampleCountBySource[.microphone] == nil, systemLatest > Int64(Self.sampleRate * 1.5) {
                // Microphone denied/unavailable: keep system audio flowing.
                flushLimit = systemLatest - chunk * 2
            } else if let micLatest, sampleCountBySource[.system] == nil, micLatest > Int64(Self.sampleRate * 1.5) {
                flushLimit = micLatest - chunk * 2
            } else {
                flushLimit = nextEmitFrame
            }
        } else if let latest = systemLatest ?? micLatest {
            flushLimit = latest - chunk
        } else {
            flushLimit = nextEmitFrame
        }
        while nextEmitFrame + chunk <= flushLimit {
            emitChunk(startFrame: nextEmitFrame, frameCount: Int(chunk))
            nextEmitFrame += chunk
        }
        pruneEmitted()
    }

    private func pruneEmitted() {
        let keepFrom = nextEmitFrame - 2 * Self.chunkFrames
        let drop = Int(max(0, keepFrom - originFrame))
        if drop > Int(Self.sampleRate) {
            left.removeFirst(drop)
            right.removeFirst(drop)
            originFrame += Int64(drop)
        }
    }

    private func emitChunk(startFrame: Int64, frameCount: Int) {
        guard let formatDescription = Self.lpcm16FormatDescription else { return }
        let baseIndex = Int(startFrame - originFrame)
        var pcm = [Int16](repeating: 0, count: frameCount * RecordingSpec.audioChannelCount)
        for i in 0..<frameCount {
            let index = baseIndex + i
            let l: Float = index >= 0 && index < left.count ? left[index] : 0
            let r: Float = index >= 0 && index < right.count ? right[index] : 0
            pcm[i * 2] = Self.clamp16(l)
            pcm[i * 2 + 1] = Self.clamp16(r)
        }
        let pts = CMTimeAdd(anchorPTS ?? .zero,
                            CMTime(value: startFrame, timescale: CMTimeScale(Self.sampleRate)))
        guard let sample = Self.makeLPCM16SampleBuffer(
            pcm: pcm,
            frameCount: frameCount,
            formatDescription: formatDescription,
            presentationTimeStamp: pts
        ) else { return }
        emittedFrameCount += Int64(frameCount)
        output(sample)
    }

    private static func clamp16(_ value: Float) -> Int16 {
        let clamped = max(-1.0, min(1.0, value))
        return Int16((clamped * Float(Int16.max)).rounded())
    }

    // MARK: - CMSampleBuffer helpers

    private static func copyPCMBuffer(
        from sample: CMSampleBuffer,
        format: AVAudioFormat,
        frames: Int
    ) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        var needed = 0
        let queryStatus = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sample,
            bufferListSizeNeededOut: &needed,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: nil
        )
        guard queryStatus == noErr, needed >= MemoryLayout<AudioBufferList>.size else { return nil }
        let bufferCount = max(1, (needed - 8) / MemoryLayout<AudioBuffer>.size)
        let abl = AudioBufferList.allocate(maximumBuffers: bufferCount)
        defer { free(abl.unsafeMutablePointer) }
        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sample,
            bufferListSizeNeededOut: nil,
            bufferListOut: abl.unsafeMutablePointer,
            bufferListSize: needed,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }
        let sourceList = UnsafeMutableAudioBufferListPointer(abl.unsafeMutablePointer)
        let destList = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        let count = min(sourceList.count, destList.count)
        guard count > 0 else { return nil }
        for i in 0..<count {
            guard let src = sourceList[i].mData, let dst = destList[i].mData else { continue }
            let bytes = min(Int(sourceList[i].mDataByteSize), Int(destList[i].mDataByteSize))
            memcpy(dst, src, bytes)
        }
        return buffer
    }

    static func makeLPCM16SampleBuffer(
        pcm: [Int16],
        frameCount: Int,
        formatDescription: CMAudioFormatDescription,
        presentationTimeStamp: CMTime
    ) -> CMSampleBuffer? {
        let byteCount = pcm.count * MemoryLayout<Int16>.size
        guard byteCount > 0 else { return nil }
        var blockBuffer: CMBlockBuffer?
        let createStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteCount,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteCount,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard createStatus == kCMBlockBufferNoErr, let blockBuffer else { return nil }
        let replaceStatus = pcm.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: base,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: byteCount
            )
        }
        guard replaceStatus == kCMBlockBufferNoErr else { return nil }
        var sampleBuffer: CMSampleBuffer?
        let sampleStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: CMItemCount(frameCount),
            presentationTimeStamp: presentationTimeStamp,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr else { return nil }
        return sampleBuffer
    }
}

private final class ConverterInputBox: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    var consumed = false

    init(buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }
}
