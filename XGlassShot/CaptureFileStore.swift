import Foundation

enum CaptureFileStore {
    static func sanitizedPrefix(_ prefix: String) -> String {
        String(prefix.filter { !$0.isNewline && !"/:\0".contains($0) }.prefix(60))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static let defaultFilenameTag = "shot"

    static func filename(
        prefix: String,
        extension fileExtension: String,
        date: Date = Date(),
        collisionIndex: Int = 0
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMdd_HHmmss"
        let safePrefix = sanitizedPrefix(prefix)
        let tag = safePrefix.isEmpty ? defaultFilenameTag : safePrefix
        let suffix = collisionIndex > 0 ? "-\(collisionIndex + 1)" : ""
        return "\(tag)_\(formatter.string(from: date))\(suffix).\(fileExtension)"
    }

    /// Returns the first short filename that does not yet exist in `directory`,
    /// appending `-2`, `-3`, ... only when a same-second capture collides.
    static func availableFilename(
        prefix: String,
        extension fileExtension: String,
        date: Date = Date(),
        in directory: URL
    ) -> String {
        var index = 0
        while true {
            let candidate = filename(prefix: prefix, extension: fileExtension, date: date, collisionIndex: index)
            let url = directory.appendingPathComponent(candidate)
            if !FileManager.default.fileExists(atPath: url.path) { return candidate }
            index += 1
        }
    }

    static func writeScreenshot(_ data: Data, to destination: URL) throws {
        try data.write(to: destination, options: .withoutOverwriting)
    }

    nonisolated static func writeGIF(_ data: Data, to destination: URL) throws {
        try data.write(to: destination, options: .withoutOverwriting)
    }

    nonisolated static func writeGIF(from stagedURL: URL, to destination: URL) throws {
        let data = try Data(contentsOf: stagedURL, options: .mappedIfSafe)
        try writeGIF(data, to: destination)
    }

    /// The source survives every failure, including a pre-existing destination.
    static func copyRecording(from source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }

    /// Only used after NSSavePanel has obtained the user's replacement confirmation.
    static func replaceRecording(from source: URL, to destination: URL) throws {
        guard source.resolvingSymlinksInPath() != destination.resolvingSymlinksInPath() else { return }
        let staged = destination.deletingLastPathComponent().appendingPathComponent(".glasscap-\(UUID().uuidString).mov")
        try FileManager.default.copyItem(at: source, to: staged)
        defer { try? FileManager.default.removeItem(at: staged) }
        _ = try FileManager.default.replaceItemAt(destination, withItemAt: staged)
    }
}
