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
    private var finishing = false

    func prepare(url: URL, bitrateFactor: Int) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard self.writer == nil else { throw RecordingWriterError.busy }
                    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
                    writer.shouldOptimizeForNetworkUse = true
                    self.writer = writer
                    self.url = url
                    self.bitrateFactor = bitrateFactor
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
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: max(1_000_000, width * height * bitrateFactor),
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                    AVVideoMaxKeyFrameIntervalKey: 60,
                    AVVideoAllowFrameReorderingKey: true
                ]
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw RecordingWriterError.setupFailed }
            writer.add(input)
            self.input = input
        }
        if writer.status == .unknown {
            guard writer.startWriting() else { throw writer.error ?? RecordingWriterError.setupFailed }
            writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sample))
        }
        guard writer.status == .writing else { throw writer.error ?? RecordingWriterError.writeFailed }
        guard let input, input.isReadyForMoreMediaData else { return }
        guard input.append(sample) else { throw writer.error ?? RecordingWriterError.writeFailed }
    }

    /// Appends a system-audio sample. Audio track creation is lazy and
    /// best-effort so video capture still succeeds if audio is unavailable.
    func appendAudio(_ sample: CMSampleBuffer) throws {
        dispatchPrecondition(condition: .onQueue(queue))
        guard !finishing, let writer, writer.status == .writing else { return }
        guard CMSampleBufferIsValid(sample), CMSampleBufferGetNumSamples(sample) > 0 else { return }
        if audioInput == nil {
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128_000
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { return }
            writer.add(input)
            self.audioInput = input
        }
        guard let audioInput, audioInput.isReadyForMoreMediaData else { return }
        if !audioInput.append(sample) {
            throw writer.error ?? RecordingWriterError.writeFailed
        }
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
        url = nil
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
