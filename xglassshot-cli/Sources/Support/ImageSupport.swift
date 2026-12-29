import CoreGraphics
import Foundation
import ImageIO

enum ImageFileError: LocalizedError {
    case unreadable(String)
    case encodeFailed

    var errorDescription: String? {
        switch self {
        case .unreadable(let path):
            return "Could not read image at \(path)."
        case .encodeFailed:
            return "Failed to encode image as PNG."
        }
    }
}

enum ImageFile {
    static func load(_ path: String) throws -> CGImage {
        let expanded = (path as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ImageFileError.unreadable(expanded)
        }
        return image
    }

    static func pngData(for image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    static func writePNG(_ image: CGImage, to url: URL, overwrite: Bool) throws {
        guard let data = pngData(for: image) else { throw ImageFileError.encodeFailed }
        if overwrite {
            try data.write(to: url, options: .atomic)
        } else {
            try data.write(to: url, options: .withoutOverwriting)
        }
    }

    static func writePNG(_ image: CGImage, toPath path: String, overwrite: Bool = true) throws {
        let expanded = (path as NSString).expandingTildeInPath
        try writePNG(image, to: URL(fileURLWithPath: expanded), overwrite: overwrite)
    }
}
