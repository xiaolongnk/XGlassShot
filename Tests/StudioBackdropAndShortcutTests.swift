import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import CaptureCore

final class StudioBackdropPreferenceTests: XCTestCase {
    private func fixture(at url: URL, width: Int = 80, height: Int = 40, red: CGFloat = 0.7) throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0.2, blue: 0.4, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "StudioBackdropTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    func testManagedStudioBackdropSurvivesUnreadableOriginalPath() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = BackgroundImageStore(
            directory: root.appendingPathComponent("managed"),
            filename: "studio-backdrop.png",
            maxPixelSize: 3840
        )
        let source = root.appendingPathComponent("My Wallpaper.png")
        try fixture(at: source, width: 100, height: 60)
        _ = try store.importImage(from: source)

        // Original path still readable -> resolves original.
        GlassCapPreferences.setStudioBackdropImagePath(source.path, in: defaults)
        GlassCapPreferences.setStudioBackdropImageName("My Wallpaper.png", in: defaults)
        XCTAssertEqual(GlassCapPreferences.resolvedStudioBackdropImageURL(in: defaults, managedStore: store), source)

        // After the original moves away (e.g. sandbox access loss on restart) the managed copy is used.
        try FileManager.default.removeItem(at: source)
        let resolved = try XCTUnwrap(GlassCapPreferences.resolvedStudioBackdropImageURL(in: defaults, managedStore: store))
        XCTAssertEqual(resolved, store.imageURL)
        XCTAssertEqual(try XCTUnwrap(CaptureThumbnail.image(at: resolved, maxPixelSize: 128)).width, 100)
    }

    func testStudioBackdropPreferencesClearNameAndFallbackToFilename() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertNil(GlassCapPreferences.studioBackdropImagePath(in: defaults))
        XCTAssertNil(GlassCapPreferences.studioBackdropImageName(in: defaults))
        XCTAssertNil(GlassCapPreferences.resolvedStudioBackdropImageURL(in: defaults))

        GlassCapPreferences.setStudioBackdropImagePath("/tmp/Studio/My Backdrop.png", in: defaults)
        XCTAssertEqual(GlassCapPreferences.studioBackdropImageName(in: defaults), "My Backdrop.png")

        GlassCapPreferences.setStudioBackdropImageName("Custom Label.png", in: defaults)
        XCTAssertEqual(GlassCapPreferences.studioBackdropImageName(in: defaults), "Custom Label.png")

        // Clearing the path must clear the display name too.
        GlassCapPreferences.setStudioBackdropImagePath(nil, in: defaults)
        XCTAssertNil(GlassCapPreferences.studioBackdropImagePath(in: defaults))
        XCTAssertNil(GlassCapPreferences.studioBackdropImageName(in: defaults))
        XCTAssertNil(GlassCapPreferences.resolvedStudioBackdropImageURL(in: defaults))
    }
}

final class CaptureSessionShortcutTests: XCTestCase {
    func testRecordingShortcutRoutesIdleToStartRecordingToStopAndBusyToIgnore() {
        var session = CaptureSession()
        XCTAssertEqual(session.recordingShortcutAction(), .startSelection)

        XCTAssertTrue(session.begin(.recording))
        XCTAssertEqual(session.recordingShortcutAction(), .ignoreBusy)
        XCTAssertEqual(session.confirm(), .recording)
        XCTAssertEqual(session.recordingShortcutAction(), .ignoreBusy)
        session.recordingStarted()
        XCTAssertEqual(session.recordingShortcutAction(), .stopActiveRecording)
        XCTAssertTrue(session.beginStop())
        XCTAssertEqual(session.recordingShortcutAction(), .ignoreBusy)
        session.finish()
        XCTAssertEqual(session.recordingShortcutAction(), .startSelection)
    }

    func testScreenshotSelectionStillReportsBusyToRecordingShortcut() {
        var session = CaptureSession()
        XCTAssertTrue(session.begin(.screenshot(.none)))
        XCTAssertEqual(session.recordingShortcutAction(), .ignoreBusy)
        session.cancelSelection()
        XCTAssertEqual(session.recordingShortcutAction(), .startSelection)
    }
}

final class VideoMediaCacheTests: XCTestCase {
    private func image(width: Int, height: Int, red: CGFloat) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0.3, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try XCTUnwrap(context.makeImage())
    }

    func testThumbnailCacheEvictsLeastRecentlyUsedAndServesHits() async throws {
        let cache = VideoMediaCache(maxThumbnails: 2, maxMetadata: 2)
        let a = try image(width: 4, height: 4, red: 1)
        let b = try image(width: 4, height: 4, red: 0.5)
        let c = try image(width: 4, height: 4, red: 0)

        let first = await cache.thumbnail(forKey: "A") { a }
        let second = await cache.thumbnail(forKey: "B") { b }
        XCTAssertEqual(first?.width, 4)
        XCTAssertEqual(second?.width, 4)
        XCTAssertEqual(cache.cachedThumbnailCount, 2)

        _ = await cache.thumbnail(forKey: "A") { a } // touch A -> B is oldest
        _ = await cache.thumbnail(forKey: "C") { c } // evicts B
        XCTAssertEqual(cache.cachedThumbnailCount, 2)

        let hitALoads = LoadCounter()
        let cachedA = await cache.thumbnail(forKey: "A") { _ = hitALoads.increment(); return a }
        XCTAssertNotNil(cachedA)
        XCTAssertEqual(hitALoads.value, 0, "Recently used entry must stay cached")

        let hitBLoads = LoadCounter()
        let reloadedB = await cache.thumbnail(forKey: "B") { _ = hitBLoads.increment(); return b }
        XCTAssertEqual(hitBLoads.value, 1, "Evicted entry must reload")
        XCTAssertNotNil(reloadedB)
    }

    func testMetadataCacheBoundsAndInvalidation() {
        let cache = VideoMediaCache(maxThumbnails: 8, maxMetadata: 2)
        let meta: (TimeInterval) -> CaptureThumbnail.VideoMetadata = { seconds in
            CaptureThumbnail.VideoMetadata(duration: seconds, naturalSize: CGSize(width: 1920, height: 1080))
        }
        cache.setMetadata(meta(1), forKey: "/tmp/captures/a.mov|meta")
        cache.setMetadata(meta(2), forKey: "/tmp/captures/b.mov|meta")
        XCTAssertEqual(cache.cachedMetadataCount, 2)
        XCTAssertEqual(cache.metadata(forKey: "/tmp/captures/a.mov|meta")?.duration, 1)

        cache.setMetadata(meta(3), forKey: "/tmp/captures/c.mov|meta")
        XCTAssertEqual(cache.cachedMetadataCount, 2)
        XCTAssertNil(cache.metadata(forKey: "/tmp/captures/b.mov|meta"), "Least-recently-used metadata must be evicted")

        cache.invalidate(pathPrefix: "/tmp/captures/a.mov|")
        XCTAssertNil(cache.metadata(forKey: "/tmp/captures/a.mov|meta"))
        XCTAssertNotNil(cache.metadata(forKey: "/tmp/captures/c.mov|meta"))
    }

    func testConcurrentThumbnailRequestsForSameKeyShareOneLoad() async throws {
        let cache = VideoMediaCache(maxThumbnails: 4, maxMetadata: 4)
        let expected = try image(width: 6, height: 6, red: 0.4)
        let loads = LoadCounter()

        async let first = cache.thumbnail(forKey: "shared") {
            _ = loads.increment()
            try? await Task.sleep(nanoseconds: 50_000_000)
            return expected
        }
        async let second = cache.thumbnail(forKey: "shared") {
            _ = loads.increment()
            try? await Task.sleep(nanoseconds: 50_000_000)
            return expected
        }
        let (a, b) = await (first, second)
        XCTAssertNotNil(a)
        XCTAssertNotNil(b)
        XCTAssertEqual(loads.value, 1, "Concurrent requests for the same cache key must coalesce")
        XCTAssertEqual(cache.cachedThumbnailCount, 1)
    }
}

private final class LoadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    @discardableResult
    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}
