import AVFoundation
import CoreMedia
import Foundation

nonisolated enum MicrophoneCaptureError: LocalizedError {
    case noInputDevice
    case invalidFormat
    case engineStartFailed(String)

    var errorDescription: String? {
        switch self {
        case .noInputDevice: return "No microphone input device is available."
        case .invalidFormat: return "The microphone audio format is not supported."
        case .engineStartFailed(let message): return "Could not start microphone capture: \(message)"
        }
    }
}

/// Apple-native microphone capture via AVAudioEngine with FaceTime-class voice
/// processing (AI ambient noise suppression + acoustic echo cancellation)
/// enabled through `AVAudioInputNode.setVoiceProcessingEnabled(true)`.
/// Falls back gracefully to unprocessed input if voice processing is declined
/// by the hardware or OS; callers may then fall back to ScreenCaptureKit mic.
nonisolated final class MicrophoneCaptureEngine: @unchecked Sendable {
    static let sampleRate: Double = RecordingSpec.audioSampleRate
    static let targetFormat: AVAudioFormat = {
        AVAudioFormat(commonFormat: .pcmFormatFloat32,
                      sampleRate: sampleRate,
                      channels: AVAudioChannelCount(RecordingSpec.audioChannelCount),
                      interleaved: true)!
    }()

    static let lpcmFloat32FormatDescription: CMAudioFormatDescription? = {
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(RecordingSpec.audioChannelCount * MemoryLayout<Float>.size),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(RecordingSpec.audioChannelCount * MemoryLayout<Float>.size),
            mChannelsPerFrame: UInt32(RecordingSpec.audioChannelCount),
            mBitsPerChannel: 32,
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

    private let noiseSuppressionEnabled: Bool
    private let queue: DispatchQueue
    private let onSample: @Sendable (CMSampleBuffer) -> Void

    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private(set) var isVoiceProcessingEnabled = false

    init(
        noiseSuppressionEnabled: Bool,
        queue: DispatchQueue,
        onSample: @escaping @Sendable (CMSampleBuffer) -> Void
    ) {
        self.noiseSuppressionEnabled = noiseSuppressionEnabled
        self.queue = queue
        self.onSample = onSample
    }

    /// Starts audio input capture. Enables Apple voice processing when
    /// `noiseSuppressionEnabled` is true and the system accepts it.
    func start() throws {
        guard engine == nil else { return }
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        var voiceProcessingActive = false
        if noiseSuppressionEnabled {
            do {
                try inputNode.setVoiceProcessingEnabled(true)
                voiceProcessingActive = inputNode.isVoiceProcessingEnabled
            } catch {
                // Graceful fallback: unprocessed input continues to work.
                voiceProcessingActive = false
            }
        }
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 8_000, format.channelCount > 0 else {
            throw MicrophoneCaptureError.noInputDevice
        }
        guard let converter = AVAudioConverter(from: format, to: Self.targetFormat) else {
            throw MicrophoneCaptureError.invalidFormat
        }
        self.converter = converter
        let bufferSize: AVAudioFrameCount = 1024
        inputNode.installTap(onBus: 0, bufferSize: bufferSize, format: format) { [weak self] buffer, when in
            self?.handleTap(buffer: buffer, when: when)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.converter = nil
            throw MicrophoneCaptureError.engineStartFailed(error.localizedDescription)
        }
        self.engine = engine
        self.isVoiceProcessingEnabled = voiceProcessingActive
    }

    func stop() {
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        self.converter = nil
        self.isVoiceProcessingEnabled = false
    }

    private func handleTap(buffer: AVAudioPCMBuffer, when: AVAudioTime) {
        guard let converter else { return }
        let format = buffer.format
        let ratio = Self.targetFormat.sampleRate / max(format.sampleRate, 1)
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.targetFormat, frameCapacity: capacity) else {
            return
        }
        let box = MicConverterInputBox(buffer: buffer)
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
        guard status != .error, conversionError == nil, output.frameLength > 0,
              let channelData = output.floatChannelData?[0],
              let formatDescription = Self.lpcmFloat32FormatDescription else {
            return
        }
        let frames = Int(output.frameLength)
        let byteCount = frames * RecordingSpec.audioChannelCount * MemoryLayout<Float>.size
        let pts: CMTime
        if when.isHostTimeValid, when.hostTime != 0 {
            pts = CMClockMakeHostTimeFromSystemUnits(when.hostTime)
        } else {
            pts = CMClockGetTime(CMClockGetHostTimeClock())
        }
        guard let sample = Self.makeFloat32StereoSampleBuffer(
            interleaved: channelData,
            byteCount: byteCount,
            frames: frames,
            formatDescription: formatDescription,
            presentationTimeStamp: pts
        ) else { return }
        queue.async { [onSample] in
            onSample(sample)
        }
    }

    static func makeFloat32StereoSampleBuffer(
        interleaved: UnsafePointer<Float>,
        byteCount: Int,
        frames: Int,
        formatDescription: CMAudioFormatDescription,
        presentationTimeStamp: CMTime
    ) -> CMSampleBuffer? {
        guard byteCount > 0, frames > 0 else { return nil }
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
        let replaceStatus = CMBlockBufferReplaceDataBytes(
            with: interleaved,
            blockBuffer: blockBuffer,
            offsetIntoDestination: 0,
            dataLength: byteCount
        )
        guard replaceStatus == kCMBlockBufferNoErr else { return nil }
        var sampleBuffer: CMSampleBuffer?
        let sampleStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: CMItemCount(frames),
            presentationTimeStamp: presentationTimeStamp,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard sampleStatus == noErr else { return nil }
        return sampleBuffer
    }
}

private final class MicConverterInputBox: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    var consumed = false

    init(buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }
}
