import Foundation
import ImageIO
import CoreGraphics
import AVFoundation

nonisolated enum CaptureThumbnail {
    struct VideoMetadata: Equatable, Sendable {
        let duration: TimeInterval
        let naturalSize: CGSize
    }

    private static let mediaCache = VideoMediaCache.shared

    static func image(at url: URL, maxPixelSize: Int = 1200) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    /// Loads a thumbnail for any supported capture media: ImageIO for images,
    /// an asynchronously generated first frame for videos.
    static func mediaImage(at url: URL, maxPixelSize: Int = 1200) async -> CGImage? {
        if CaptureHistory.isVideo(url) {
            return await videoImage(at: url, maxPixelSize: maxPixelSize)
        }
        guard CaptureHistory.isImage(url) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            image(at: url, maxPixelSize: maxPixelSize)
        }.value
    }

    static func videoImage(at url: URL, maxPixelSize: Int = 1200) async -> CGImage? {
        let key = cacheKey(for: url, suffix: "thumb|\(maxPixelSize)")
        return await mediaCache.thumbnail(forKey: key) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            guard let result = try? await generator.image(at: .zero) else { return nil }
            return result.image
        }
    }

    static func videoMetadata(at url: URL) async -> VideoMetadata? {
        let key = cacheKey(for: url, suffix: "meta")
        if let cached = mediaCache.metadata(forKey: key) { return cached }

        let asset = AVURLAsset(url: url)
        let time = try? await asset.load(.duration)
        var naturalSize = CGSize.zero
        if let tracks = try? await asset.loadTracks(withMediaType: .video),
           let track = tracks.first,
           let size = try? await track.load(.naturalSize),
           let transform = try? await track.load(.preferredTransform) {
            let transformed = size.applying(transform)
            naturalSize = CGSize(width: abs(transformed.width), height: abs(transformed.height))
        }
        let seconds = time.map { CMTimeGetSeconds($0) } ?? 0
        let metadata = VideoMetadata(
            duration: seconds.isFinite ? max(0, seconds) : 0,
            naturalSize: naturalSize
        )
        mediaCache.setMetadata(metadata, forKey: key)
        return metadata
    }

    private static func cacheKey(for url: URL, suffix: String) -> String {
        "\(CaptureHistory.normalizedURL(url).path)|\(suffix)"
    }
}

/// Process-wide, lock-protected thumbnail/metadata cache shared by history
/// rows, the preview card and the topbar metadata pill.
nonisolated final class VideoMediaCache: @unchecked Sendable {
    static let shared = VideoMediaCache()

    private let lock = NSLock()
    private var thumbnails: [String: CGImage] = [:]
    private var metadata: [String: CaptureThumbnail.VideoMetadata] = [:]
    private var inFlight: [String: Task<CGImage?, Never>] = [:]

    func thumbnail(
        forKey key: String,
        load: @escaping @Sendable () async -> CGImage?
    ) async -> CGImage? {
        lock.lock()
        if let cached = thumbnails[key] {
            lock.unlock()
            return cached
        }
        if let task = inFlight[key] {
            lock.unlock()
            return await task.value
        }
        let task = Task.detached(priority: .utility) { await load() }
        inFlight[key] = task
        lock.unlock()

        let image = await task.value

        lock.lock()
        inFlight[key] = nil
        if let image { thumbnails[key] = image }
        lock.unlock()
        return image
    }

    func metadata(forKey key: String) -> CaptureThumbnail.VideoMetadata? {
        lock.lock()
        defer { lock.unlock() }
        return metadata[key]
    }

    func setMetadata(_ value: CaptureThumbnail.VideoMetadata, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        metadata[key] = value
    }
}
