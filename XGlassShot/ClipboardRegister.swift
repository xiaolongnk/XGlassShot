import Foundation
import AppKit
import Combine
import Darwin

/// Copies a capture's exact POSIX path for use in terminals and other tools.
enum CapturePathClipboard {
    @discardableResult
    static func copyPath(of url: URL, to pasteboard: NSPasteboard = .general) -> Bool {
        let path = url.path
        guard !path.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(path, forType: .string)
    }

    /// The user's real home folder even inside the App Sandbox, where
    /// `FileManager.homeDirectoryForCurrentUser` points at the container.
    static func userHomeDirectory() -> URL {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// Shortens the user's home folder to `~` for compact toast copy.
    static func abbreviatedPath(of url: URL, home: URL? = nil) -> String {
        let path = url.path
        let homePath = (home ?? userHomeDirectory()).path
        if homePath == "/" { return path }
        if path == homePath { return "~" }
        if path.hasPrefix(homePath + "/") { return "~" + String(path.dropFirst(homePath.count)) }
        return path
    }
}

struct ClipboardEntry: Identifiable {
    let id: UUID
    let capturedAt: Date
    let imageURL: URL
    let thumbnail: NSImage
    let copiedText: String?
}

@MainActor
final class ClipboardRegisterManager: ObservableObject {
    static let shared = ClipboardRegisterManager()
    private static let historyKey = "captureHistoryV1"
    @Published private(set) var history = CaptureHistory()
    @Published private(set) var previewURL: URL?
    @Published private(set) var previewThumbnail: NSImage?
    @Published private(set) var isLoadingPreview = false
    @Published private(set) var historyThumbnails: [URL: NSImage] = [:]
    private let defaults: UserDefaults
    private var copiedText: [UUID: String] = [:]
    private var previewAccess: URL?
    private var previewGeneration = UUID()
    private var scanGeneration = UUID()
    private var latestCaptureURL: URL?
    private var thumbnailRequests: Set<URL> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.historyKey),
           let restored = try? JSONDecoder().decode(CaptureHistory.self, from: data) {
            history.merge(restored.entries)
        }
    }

    /// The menu keeps five items; the preview can browse all retained records.
    var entries: [ClipboardEntry] {
        history.entries.prefix(5).compactMap { entry in
            if let cached = historyThumbnails[entry.url] {
                return ClipboardEntry(
                    id: entry.id,
                    capturedAt: entry.capturedAt,
                    imageURL: resolvedURL(for: entry),
                    thumbnail: cached,
                    copiedText: copiedText[entry.id]
                )
            }
            return withAccess(to: entry) { url in
                if let image = CaptureThumbnail.image(at: url, maxPixelSize: 160) {
                    let nsImage = NSImage(cgImage: image, size: .zero)
                    historyThumbnails[entry.url] = nsImage
                    return ClipboardEntry(id: entry.id, capturedAt: entry.capturedAt, imageURL: url,
                        thumbnail: nsImage, copiedText: copiedText[entry.id])
                }
                guard CaptureHistory.isVideo(url) else { return nil }
                let symbol = NSImage(systemSymbolName: "video.fill", accessibilityDescription: nil)
                    ?? NSImage(size: NSSize(width: 32, height: 22))
                return ClipboardEntry(id: entry.id, capturedAt: entry.capturedAt, imageURL: url,
                    thumbnail: symbol, copiedText: copiedText[entry.id])
            }
        }
    }

    func prepare(latestURL: URL?, bookmark: Data?) {
        showLatest(url: latestURL)
        if let latestURL, CaptureHistory.isSupportedMedia(latestURL), history.position(of: latestURL) == nil {
            let date = (try? latestURL.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            history.record(CaptureHistoryEntry(url: latestURL, capturedAt: date, bookmark: bookmark))
            persist()
        }
    }

    func refresh(in directory: URL) {
        let generation = UUID()
        scanGeneration = generation
        Task {
            let discovered = await Task.detached(priority: .utility) { CaptureHistory.discover(in: directory) }.value
            guard scanGeneration == generation else { return }
            history.merge(discovered.map { item in
                var item = item
                item.bookmark = bookmark(for: item.url)
                return item
            })
            persist()
            if latestCaptureURL == nil, previewURL == nil { browse(.older, from: nil) }
        }
    }

    func addEntry(imageURL: URL) {
        guard CaptureHistory.isSupportedMedia(imageURL) else { return }
        history.record(CaptureHistoryEntry(url: imageURL, capturedAt: Date(), bookmark: bookmark(for: imageURL)))
        persist()
    }

    func showLatest(url: URL?) {
        latestCaptureURL = url
        previewGeneration = UUID()
        previewAccess?.stopAccessingSecurityScopedResource()
        previewAccess = nil
        previewURL = nil
        previewThumbnail = nil
        isLoadingPreview = false
    }

    @discardableResult
    func browse(_ direction: CaptureHistory.Direction, from currentURL: URL?) -> Bool {
        if returnsToLatestRecording(direction, from: currentURL) {
            showLatest(url: latestCaptureURL)
            return true
        }
        while let entry = history.neighbor(of: currentURL, direction: direction) {
            if loadPreview(entry) { return true }
        }
        return false
    }

    /// Jumps directly to a history entry (filmstrip thumbnail click).
    @discardableResult
    func preview(_ url: URL) -> Bool {
        let normalized = CaptureHistory.normalizedURL(url)
        if let latestCaptureURL, !CaptureHistory.isImage(latestCaptureURL),
           CaptureHistory.normalizedURL(latestCaptureURL) == normalized {
            showLatest(url: latestCaptureURL)
            return true
        }
        guard let entry = history.entries.first(where: { $0.url == normalized }) else { return false }
        return loadPreview(entry)
    }

    /// Selects a history card. When the single-click copy preference is enabled, also copies
    /// the capture to the pasteboard in the same click.
    @discardableResult
    func selectHistoryItem(
        _ url: URL,
        copyImmediately: Bool,
        to pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard preview(url) else { return false }
        guard copyImmediately else { return false }
        if CaptureHistory.isVideo(url) {
            return copyVideoFile(at: url, to: pasteboard)
        }
        return copyImage(at: url, to: pasteboard)
    }

    private func loadPreview(_ entry: CaptureHistoryEntry) -> Bool {
        let url = resolvedURL(for: entry)
        let accessed = url.startAccessingSecurityScopedResource()
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            if accessed { url.stopAccessingSecurityScopedResource() }
            history.remove(entry.url)
            persist()
            return false
        }
        previewAccess?.stopAccessingSecurityScopedResource()
        previewAccess = accessed ? url : nil
        if CaptureHistory.normalizedURL(url) != entry.url {
            var moved = entry
            moved.url = url
            moved.bookmark = bookmark(for: url) ?? entry.bookmark
            history.remove(entry.url)
            history.merge([moved])
            persist()
        }
        previewURL = url
        previewThumbnail = nil
        isLoadingPreview = true
        let generation = UUID()
        previewGeneration = generation
        Task {
            let image = await CaptureThumbnail.mediaImage(at: url, maxPixelSize: 1200)
            guard previewGeneration == generation else { return }
            previewThumbnail = image.map { NSImage(cgImage: $0, size: .zero) }
            isLoadingPreview = false
        }
        return true
    }

    /// Cached 38×24 filmstrip thumbnail for a history entry.
    func historyThumbnail(for url: URL) -> NSImage? {
        historyThumbnails[CaptureHistory.normalizedURL(url)]
    }

    func requestHistoryThumbnail(for url: URL) {
        let key = CaptureHistory.normalizedURL(url)
        guard historyThumbnails[key] == nil, !thumbnailRequests.contains(key) else { return }
        guard let entry = history.entries.first(where: { $0.url == key }) else { return }
        thumbnailRequests.insert(key)
        let resolved = resolvedURL(for: entry)
        Task {
            let accessed = resolved.startAccessingSecurityScopedResource()
            let maxPixelSize = CaptureHistory.isVideo(resolved) ? 280 : 140
            let image = await CaptureThumbnail.mediaImage(at: resolved, maxPixelSize: maxPixelSize)
            if accessed { resolved.stopAccessingSecurityScopedResource() }
            thumbnailRequests.remove(key)
            guard let image else { return }
            historyThumbnails[key] = NSImage(cgImage: image, size: .zero)
        }
    }

    /// Moves a capture to the macOS Trash and forgets it once the file operation succeeds.
    @discardableResult
    func trash(url: URL) throws -> Bool {
        let normalized = CaptureHistory.normalizedURL(url)
        let entry = history.entries.first { $0.url == normalized }
        let resolved = entry.map(resolvedURL(for:)) ?? url
        let accessed = resolved.startAccessingSecurityScopedResource()
        defer { if accessed { resolved.stopAccessingSecurityScopedResource() } }
        try FileManager.default.trashItem(at: resolved, resultingItemURL: nil)
        remove(url: entry?.url ?? url)
        return true
    }

    func remove(url: URL) {
        let normalized = CaptureHistory.normalizedURL(url)
        if let entry = history.entries.first(where: { $0.url == normalized }) {
            copiedText.removeValue(forKey: entry.id)
        }
        history.remove(url)
        historyThumbnails.removeValue(forKey: normalized)
        thumbnailRequests.remove(normalized)
        CaptureThumbnail.invalidate(url: normalized)
        persist()
        if let previewURL, CaptureHistory.normalizedURL(previewURL) == normalized {
            previewGeneration = UUID()
            previewAccess?.stopAccessingSecurityScopedResource()
            previewAccess = nil
            self.previewURL = nil
            previewThumbnail = nil
            isLoadingPreview = false
        }
    }

    func canBrowse(_ direction: CaptureHistory.Direction, from url: URL?) -> Bool {
        returnsToLatestRecording(direction, from: url) || history.neighbor(of: url, direction: direction) != nil
    }

    private func returnsToLatestRecording(_ direction: CaptureHistory.Direction, from url: URL?) -> Bool {
        direction == .newer && history.position(of: url) == 0 &&
            latestCaptureURL.map { !CaptureHistory.isImage($0) } == true
    }

    func setOCRText(_ text: String, forURL url: URL) {
        guard let position = history.position(of: url) else { return }
        copiedText[history.entries[position].id] = text
    }

    /// Refreshes both the full preview and sidebar thumbnail after an in-place annotation save.
    func reloadImageCaches(for url: URL) {
        let key = CaptureHistory.normalizedURL(url)
        historyThumbnails.removeValue(forKey: key)
        thumbnailRequests.remove(key)
        CaptureThumbnail.invalidate(url: key)
        requestHistoryThumbnail(for: key)
        if let previewURL, CaptureHistory.normalizedURL(previewURL) == key,
           let entry = history.entries.first(where: { $0.url == key }) {
            _ = loadPreview(entry)
        }
    }

    @discardableResult
    func copyImage(at url: URL, to pasteboard: NSPasteboard = .general) -> Bool {
        let position = history.position(of: url)
        let entry = position.map { history.entries[$0] } ?? CaptureHistoryEntry(url: url, capturedAt: Date())
        return withAccess(to: entry) { source in
            writeImage(at: source, to: pasteboard)
        }
    }

    /// Copies a video file URL to the pasteboard instead of rasterizing pixels.
    @discardableResult
    func copyVideoFile(at url: URL, to pasteboard: NSPasteboard = .general) -> Bool {
        let position = history.position(of: url)
        let entry = position.map { history.entries[$0] } ?? CaptureHistoryEntry(url: url, capturedAt: Date())
        return withAccess(to: entry) { source in
            writeFileURL(at: source, to: pasteboard)
        }
    }

    @discardableResult
    func copyEntry(id: UUID, to pasteboard: NSPasteboard = .general) -> Bool {
        guard let record = history.entries.first(where: { $0.id == id }) else { return false }
        let copied = withAccess(to: record) { source -> Bool in
            if CaptureHistory.isVideo(source) { return writeFileURL(at: source, to: pasteboard) }
            return writeImage(at: source, to: pasteboard)
        }
        guard copied else { return false }
        if let text = copiedText[record.id], !text.isEmpty {
            pasteboard.setString(text, forType: .string)
        }
        return true
    }

    func copyToPasteboard(entry: ClipboardEntry, to pasteboard: NSPasteboard = .general) {
        _ = copyEntry(id: entry.id, to: pasteboard)
    }

    private func writeFileURL(at url: URL, to pasteboard: NSPasteboard) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([url as NSURL])
    }

    private func writeImage(at url: URL, to pasteboard: NSPasteboard) -> Bool {
        if CaptureHistory.isGIF(url) {
            guard let gifData = try? Data(contentsOf: url), !gifData.isEmpty else { return false }
            pasteboard.clearContents()
            pasteboard.writeObjects([url as NSURL])
            pasteboard.setData(gifData, forType: NSPasteboard.PasteboardType("com.compuserve.gif"))
            if let image = NSImage(data: gifData), image.isValid, let tiff = image.tiffRepresentation {
                pasteboard.setData(tiff, forType: .tiff)
            }
            return true
        }
        guard let image = NSImage(contentsOf: url), image.isValid else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([image])
    }

    private func bookmark(for url: URL) -> Data? {
        try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private func resolvedURL(for entry: CaptureHistoryEntry) -> URL {
        guard let bookmark = entry.bookmark else { return entry.url }
        var stale = false
        return (try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
                         bookmarkDataIsStale: &stale)) ?? entry.url
    }

    private func withAccess<T>(to entry: CaptureHistoryEntry, perform: (URL) -> T) -> T {
        let url = resolvedURL(for: entry)
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        return perform(url)
    }

    private func persist() {
        let retainedURLs = Set(history.entries.map(\.url))
        if historyThumbnails.count > retainedURLs.count {
            historyThumbnails = historyThumbnails.filter { retainedURLs.contains($0.key) }
        }
        if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: Self.historyKey) }
    }
}
