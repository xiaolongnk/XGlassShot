import Foundation
import AVFoundation

/// All writer state, including failure and finalization, belongs to this queue.
nonisolated final class RecordingWriter: @unchecked Sendable {
    let queue = DispatchQueue(label: "com.glasscap.writer")
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var url: URL?
    private var bitrateFactor = 4
    private var explicitVideoBitrate: Int?
    private var frameRate = 60
    private var mixerSystemEnabled = true
    private var mixerMicrophoneEnabled = false
    private var mixerNoiseSuppressionEnabled = true
    private var mixer: StereoAudioMixer?
    private var sessionStartTime: CMTime?
    private var finishing = false

    /// Legacy/v2.0 entry point: bitrate is derived from frame dimensions × bitrateFactor.
    func prepare(url: URL, bitrateFactor: Int) async throws {
        try await prepare(url: url,
                          explicitBitrate: nil,
                          bitrateFactor: bitrateFactor,
                          fps: 60,
                          systemAudioEnabled: true,
                          microphoneEnabled: false)
    }

    /// v2.1 studio entry point: explicit H.264 High Profile bitrate (24–35 Mbps
    /// for 4K, 12–16 Mbps for 1080p) plus optional system + microphone mixing.
    func prepare(
        url: URL,
        videoBitrate: Int,
        fps: Int,
        systemAudioEnabled: Bool,
        microphoneEnabled: Bool,
        micNoiseSuppressionEnabled: Bool = true
    ) async throws {
        try await prepare(url: url,
                          explicitBitrate: max(1_000_000, videoBitrate),
                          bitrateFactor: 4,
                          fps: fps,
                          systemAudioEnabled: systemAudioEnabled,
                          microphoneEnabled: microphoneEnabled,
                          micNoiseSuppressionEnabled: micNoiseSuppressionEnabled)
    }

    private func prepare(
        url: URL,
        explicitBitrate: Int?,
        bitrateFactor: Int,
        fps: Int,
        systemAudioEnabled: Bool,
        microphoneEnabled: Bool,
        micNoiseSuppressionEnabled: Bool = true
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard self.writer == nil else { throw RecordingWriterError.busy }
                    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
                    writer.shouldOptimizeForNetworkUse = true
                    self.writer = writer
                    self.url = url
                    self.bitrateFactor = bitrateFactor
                    self.explicitVideoBitrate = explicitBitrate
                    self.frameRate = max(15, min(fps, 120))
                    self.mixerSystemEnabled = systemAudioEnabled
                    self.mixerMicrophoneEnabled = microphoneEnabled
                    self.mixerNoiseSuppressionEnabled = micNoiseSuppressionEnabled
                    self.mixer = nil
                    self.sessionStartTime = nil
                    self.input = nil
                    self.audioInput = nil
                    // AVAssetWriter requires all inputs to be added before startWriting();
                    // configure the mixed AAC 48 kHz stereo 192 kbps audio track upfront.
                    if systemAudioEnabled || microphoneEnabled {
                        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                            AVFormatIDKey: kAudioFormatMPEG4AAC,
                            AVSampleRateKey: StereoAudioMixer.sampleRate,
                            AVNumberOfChannelsKey: StereoAudioMixer.channelCount,
                            AVEncoderBitRateKey: StereoAudioMixer.bitrate
                        ])
                        audio.expectsMediaDataInRealTime = true
                        if writer.canAdd(audio) {
                            writer.add(audio)
                            self.audioInput = audio
                        }
                    }
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    /// Called directly on the stream's sample-handler queue; never re-enqueues frames.
    func append(_ sample: CMSampleBuffer) throws {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !finishing, let writer else { return }
        guard CMSampleBufferIsValid(sample), CMSampleBufferGetNumSamples(sample) > 0,
              CMSampleBufferGetImageBuffer(sample) != nil else { return }
        if input == nil {
            guard let format = CMSampleBufferGetFormatDescription(sample) else { return }
            let dimensions = CMVideoFormatDescriptionGetDimensions(format)
            let width = (Int(dimensions.width) + 1) & ~1
            let height = (Int(dimensions.height) + 1) & ~1
            let bitrate = explicitVideoBitrate ?? max(1_000_000, width * height * bitrateFactor)
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: bitrate,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                    AVVideoMaxKeyFrameIntervalKey: max(frameRate * 2, 30),
                    AVVideoAllowFrameReorderingKey: true
                ]
            ])
            videoInput.expectsMediaDataInRealTime = true
            guard writer.canAdd(videoInput) else { throw RecordingWriterError.setupFailed }
            writer.add(videoInput)
            self.input = videoInput
        }
        if writer.status == .unknown {
            guard writer.startWriting() else { throw writer.error ?? RecordingWriterError.setupFailed }
            let start = CMSampleBufferGetPresentationTimeStamp(sample)
            writer.startSession(atSourceTime: start)
            sessionStartTime = start
        }
        guard writer.status == .writing else { throw writer.error ?? RecordingWriterError.writeFailed }
        guard let input, input.isReadyForMoreMediaData else { return }
        guard input.append(sample) else { throw writer.error ?? RecordingWriterError.writeFailed }
    }

    /// Appends system-audio or microphone samples. Both sources are mixed into
    /// a single AAC 48 kHz stereo 192 kbps track. Best-effort so video capture
    /// still succeeds if audio is unavailable.
    func appendAudio(_ sample: CMSampleBuffer, source: AudioSampleSource = .system) throws {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !finishing, let writer, writer.status == .writing, let sessionStartTime else { return }
        guard CMSampleBufferIsValid(sample), CMSampleBufferGetNumSamples(sample) > 0 else { return }
        guard audioInput != nil else { return }
        switch source {
        case .system: guard mixerSystemEnabled else { return }
        case .microphone: guard mixerMicrophoneEnabled else { return }
        }
        if mixer == nil {
            let newMixer = StereoAudioMixer(
                minimumPTS: sessionStartTime,
                systemEnabled: mixerSystemEnabled,
                microphoneEnabled: mixerMicrophoneEnabled,
                noiseSuppressionEnabled: mixerNoiseSuppressionEnabled
            ) { [weak self] mixedSample in
                guard let self, let input = self.audioInput, input.isReadyForMoreMediaData else { return }
                _ = input.append(mixedSample)
            }
            self.mixer = newMixer
        }
        mixer?.process(sample, source: source)
    }

    func finish() async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard !self.finishing else {
                    continuation.resume(throwing: RecordingWriterError.busy)
                    return
                }
                guard let writer = self.writer, let url = self.url else {
                    continuation.resume(throwing: RecordingWriterError.noFrames)
                    return
                }
                guard writer.status == .writing else {
                    let error = writer.error ?? RecordingWriterError.noFrames
                    if writer.status == .unknown { writer.cancelWriting() }
                    self.reset()
                    continuation.resume(throwing: error)
                    return
                }
                self.finishing = true
                self.mixer?.finish()
                self.input?.markAsFinished()
                self.audioInput?.markAsFinished()
                writer.finishWriting {
                    self.queue.async {
                        self.reset()
                        if writer.status == .completed { continuation.resume(returning: url) }
                        else { continuation.resume(throwing: writer.error ?? RecordingWriterError.writeFailed) }
                    }
                }
            }
        }
    }

    func cancel() async {
        await withCheckedContinuation { continuation in
            queue.async {
                if let writer = self.writer, writer.status == .writing || writer.status == .unknown {
                    writer.cancelWriting()
                }
                self.reset()
                continuation.resume()
            }
        }
    }

    private func reset() {
        writer = nil
        input = nil
        audioInput = nil
        mixer = nil
        sessionStartTime = nil
        url = nil
        explicitVideoBitrate = nil
        finishing = false
    }
}

nonisolated enum RecordingWriterError: LocalizedError {
    case busy, setupFailed, writeFailed, noFrames
    var errorDescription: String? {
        switch self {
        case .busy: return "A recording is already being prepared or saved."
        case .setupFailed: return "The video encoder could not start. Please try a smaller capture area."
        case .writeFailed: return "The recording could not be written. Check available disk space."
        case .noFrames: return "No video frames were captured. Please record for a little longer."
        }
    }
}
