import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

/// Keeps a bounded, metadata-free copy so wallpaper survives moving the original file
/// and retains read access across App Sandbox restarts.
nonisolated struct BackgroundImageStore: Sendable {
    let directory: URL
    var filename: String = "background.png"
    var maxPixelSize: Int = 2400
    var imageURL: URL { directory.appendingPathComponent(filename) }

    static var applicationStore: Self {
        Self(directory: URL.applicationSupportDirectory.appendingPathComponent("GlassCap/Appearance", isDirectory: true))
    }

    static var studioBackdropStore: Self {
        Self(
            directory: URL.applicationSupportDirectory.appendingPathComponent("GlassCap/Appearance", isDirectory: true),
            filename: "studio-backdrop.png",
            maxPixelSize: 3840
        )
    }

    enum ImportError: Error { case unreadableImage, encodingFailed }

    func load() -> CGImage? { CaptureThumbnail.image(at: imageURL, maxPixelSize: maxPixelSize) }

    func importImage(from url: URL) throws -> CGImage {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        guard let image = CaptureThumbnail.image(at: url, maxPixelSize: maxPixelSize) else {
            throw ImportError.unreadableImage
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw ImportError.encodingFailed
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImportError.encodingFailed }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Validate and encode before touching the current background; atomic replacement keeps failures safe.
        try (data as Data).write(to: imageURL, options: .atomic)
        return image
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: imageURL.path) { try FileManager.default.removeItem(at: imageURL) }
    }
}
