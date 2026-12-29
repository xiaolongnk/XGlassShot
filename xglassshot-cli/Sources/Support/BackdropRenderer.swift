import CoreGraphics
import Foundation
import ImageIO

enum BackdropPreset: String, CaseIterable {
    case peach
    case aurora
    case ocean
    case midnight
    case slate
}

enum BackdropError: LocalizedError {
    case unknown(String)
    case renderFailed

    var errorDescription: String? {
        switch self {
        case .unknown(let spec):
            let names = BackdropPreset.allCases.map(\.rawValue).joined(separator: ", ")
            return "Unknown --backdrop '\(spec)'. Use a preset (\(names)) or a local image path."
        case .renderFailed:
            return "Failed to render backdrop."
        }
    }
}

fileprivate struct RGB {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat

    init(_ hex: UInt32) {
        self.r = CGFloat((hex >> 16) & 0xFF) / 255.0
        self.g = CGFloat((hex >> 8) & 0xFF) / 255.0
        self.b = CGFloat(hex & 0xFF) / 255.0
    }
}

private struct Orb {
    let center: CGPoint   // normalized, origin bottom-left
    let radius: CGFloat   // normalized to min dimension
    let color: RGB
    let alpha: CGFloat
    let screen: Bool
}

enum BackdropRenderer {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    fileprivate static func color(_ rgb: RGB, alpha: CGFloat = 1.0) -> CGColor {
        CGColor(colorSpace: colorSpace, components: [rgb.r, rgb.g, rgb.b, alpha])!
    }

    static func render(preset: BackdropPreset, size: CGSize) -> CGImage? {
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }

        let w = CGFloat(width)
        let h = CGFloat(height)
        let palette = palette(for: preset)

        // Diagonal base gradient, top-left to bottom-right.
        let gradientColors = palette.base.map { color($0, alpha: 1.0) } as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: gradientColors,
                                     locations: palette.baseLocations) {
            ctx.drawLinearGradient(gradient,
                                   start: CGPoint(x: 0, y: h),
                                   end: CGPoint(x: w, y: 0),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        // Soft aurora / studio glow orbs.
        let minDim = min(w, h)
        for orb in palette.orbs {
            let center = CGPoint(x: orb.center.x * w, y: orb.center.y * h)
            let radius = orb.radius * minDim
            ctx.saveGState()
            if orb.screen { ctx.setBlendMode(.screen) }
            let colors = [color(orb.color, alpha: orb.alpha),
                          color(orb.color, alpha: orb.alpha * 0.35),
                          color(orb.color, alpha: 0.0)] as CFArray
            if let radial = CGGradient(colorsSpace: colorSpace, colors: colors,
                                       locations: [0.0, 0.55, 1.0]) {
                ctx.drawRadialGradient(radial,
                                       startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: radius,
                                       options: [])
            }
            ctx.restoreGState()
        }

        // Subtle vignette for boutique depth.
        if palette.vignetteAlpha > 0 {
            let colors = [color(RGB(0x000000), alpha: 0.0),
                          color(RGB(0x000000), alpha: palette.vignetteAlpha)] as CFArray
            if let radial = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.55, 1.0]) {
                let center = CGPoint(x: w / 2, y: h / 2)
                ctx.drawRadialGradient(radial, startCenter: center, startRadius: 0,
                                       endCenter: center, endRadius: max(w, h) * 0.72,
                                       options: [.drawsAfterEndLocation])
            }
        }

        return ctx.makeImage()
    }

    /// Renders either a built-in preset or a local wallpaper image (aspect-filled).
    static func render(spec: String, size: CGSize) throws -> CGImage {
        let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        if let preset = BackdropPreset(rawValue: trimmed.lowercased()) {
            guard let image = render(preset: preset, size: size) else { throw BackdropError.renderFailed }
            return image
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: expanded) {
            guard let filled = aspectFill(path: expanded, size: size) else { throw BackdropError.renderFailed }
            return filled
        }
        // Unknown non-existent path: if it looks like a path, still report unknown backdrop.
        throw BackdropError.unknown(trimmed)
    }

    private static func aspectFill(path: String, size: CGSize) -> CGImage? {
        let url = URL(fileURLWithPath: path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        let imgW = CGFloat(image.width)
        let imgH = CGFloat(image.height)
        let scale = max(CGFloat(width) / imgW, CGFloat(height) / imgH)
        let drawW = imgW * scale
        let drawH = imgH * scale
        let rect = CGRect(x: (CGFloat(width) - drawW) / 2,
                          y: (CGFloat(height) - drawH) / 2,
                          width: drawW, height: drawH)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        return ctx.makeImage()
    }

    private struct Palette {
        let base: [RGB]
        let baseLocations: [CGFloat]
        let orbs: [Orb]
        let vignetteAlpha: CGFloat
    }

    private static func palette(for preset: BackdropPreset) -> Palette {
        switch preset {
        case .peach:
            // Warm morning sunrise peach — matches HappyDiary & Ontide brand.
            return Palette(
                base: [RGB(0xFFF6EC), RGB(0xFFD8BE), RGB(0xFFB39B)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.18, y: 0.80), radius: 0.72, color: RGB(0xFFE9A8), alpha: 0.85, screen: false),
                    Orb(center: CGPoint(x: 0.88, y: 0.18), radius: 0.78, color: RGB(0xFF8F7A), alpha: 0.60, screen: false),
                    Orb(center: CGPoint(x: 0.55, y: 0.95), radius: 0.52, color: RGB(0xFFFBF4), alpha: 0.70, screen: false),
                    Orb(center: CGPoint(x: 0.05, y: 0.10), radius: 0.50, color: RGB(0xFFC7A8), alpha: 0.55, screen: false)
                ],
                vignetteAlpha: 0.05)

        case .aurora:
            // Apple Design Award 2026 soft lavender / sky / peach aurora mesh.
            return Palette(
                base: [RGB(0xBFD4FF), RGB(0xD9C8FF), RGB(0xFFD9D2)],
                baseLocations: [0.0, 0.52, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.16, y: 0.74), radius: 0.74, color: RGB(0x8EDBFF), alpha: 0.80, screen: false),
                    Orb(center: CGPoint(x: 0.82, y: 0.80), radius: 0.70, color: RGB(0xC7B4FF), alpha: 0.78, screen: false),
                    Orb(center: CGPoint(x: 0.84, y: 0.14), radius: 0.72, color: RGB(0xFFBFAE), alpha: 0.72, screen: false),
                    Orb(center: CGPoint(x: 0.22, y: 0.20), radius: 0.62, color: RGB(0xB6F3E4), alpha: 0.62, screen: false),
                    Orb(center: CGPoint(x: 0.50, y: 0.50), radius: 0.55, color: RGB(0xF2D4FF), alpha: 0.45, screen: false)
                ],
                vignetteAlpha: 0.04)

        case .ocean:
            // Deep liquid-glass cobalt & teal.
            return Palette(
                base: [RGB(0x06173F), RGB(0x0A3A86), RGB(0x0E7490)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.22, y: 0.78), radius: 0.78, color: RGB(0x2E6BFF), alpha: 0.72, screen: true),
                    Orb(center: CGPoint(x: 0.82, y: 0.26), radius: 0.80, color: RGB(0x22D3C5), alpha: 0.62, screen: true),
                    Orb(center: CGPoint(x: 0.62, y: 0.92), radius: 0.52, color: RGB(0x7DD3FC), alpha: 0.45, screen: true),
                    Orb(center: CGPoint(x: 0.08, y: 0.14), radius: 0.55, color: RGB(0x14B8A6), alpha: 0.40, screen: true)
                ],
                vignetteAlpha: 0.30)

        case .midnight:
            // Sleek dark obsidian & indigo glow.
            return Palette(
                base: [RGB(0x05060B), RGB(0x0C0E20), RGB(0x151533)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.24, y: 0.76), radius: 0.74, color: RGB(0x4F46E5), alpha: 0.62, screen: true),
                    Orb(center: CGPoint(x: 0.82, y: 0.30), radius: 0.76, color: RGB(0x8B5CF6), alpha: 0.45, screen: true),
                    Orb(center: CGPoint(x: 0.55, y: 0.06), radius: 0.58, color: RGB(0x2563EB), alpha: 0.38, screen: true),
                    Orb(center: CGPoint(x: 0.92, y: 0.92), radius: 0.44, color: RGB(0x818CF8), alpha: 0.30, screen: true)
                ],
                vignetteAlpha: 0.35)

        case .slate:
            // Minimalist neutral studio light gray.
            return Palette(
                base: [RGB(0xF7F8FA), RGB(0xEAEDF1), RGB(0xD8DEE5)],
                baseLocations: [0.0, 0.55, 1.0],
                orbs: [
                    Orb(center: CGPoint(x: 0.26, y: 0.82), radius: 0.78, color: RGB(0xFFFFFF), alpha: 0.85, screen: false),
                    Orb(center: CGPoint(x: 0.84, y: 0.18), radius: 0.72, color: RGB(0xC3CBD5), alpha: 0.45, screen: false),
                    Orb(center: CGPoint(x: 0.60, y: 0.55), radius: 0.60, color: RGB(0xDCE7F5), alpha: 0.50, screen: false)
                ],
                vignetteAlpha: 0.05)
        }
    }
}

enum ImageCompositor {
    /// Composites the window image centered over an optional backdrop with soft shadow,
    /// rounded corners and breathing padding. If `backdrop` is nil the padding is transparent.
    static func compose(window: CGImage, backdrop: CGImage?, padding: CGFloat, quality: PixelQuality) -> CGImage? {
        let windowSize = CGSize(width: window.width, height: window.height)
        let plan = BeautifyLayout.plan(pixelSize: windowSize, padding: padding, quality: quality)
        let width = max(1, Int(plan.outputSize.width.rounded()))
        let height = max(1, Int(plan.outputSize.height.rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: BackdropRenderer.colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .high

        if let backdrop {
            let target = CGRect(x: 0, y: 0, width: width, height: height)
            if backdrop.width == width && backdrop.height == height {
                ctx.draw(backdrop, in: target)
            } else {
                ctx.draw(backdrop, in: target)
            }
        }

        let path = CGPath(roundedRect: plan.windowRect,
                          cornerWidth: plan.cornerRadius,
                          cornerHeight: plan.cornerRadius,
                          transform: nil)

        if backdrop != nil {
            // Soft studio drop shadow under the window frame.
            ctx.saveGState()
            ctx.setShadow(offset: plan.shadowOffset, blur: plan.shadowBlur,
                          color: CGColor(colorSpace: BackdropRenderer.colorSpace,
                                         components: [0, 0, 0, 0.34])!)
            ctx.setFillColor(CGColor(colorSpace: BackdropRenderer.colorSpace,
                                     components: [0.06, 0.06, 0.09, 1.0])!)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Rounded window image.
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.draw(window, in: plan.windowRect)
        ctx.restoreGState()

        // Subtle specular hairline border.
        if backdrop != nil {
            ctx.saveGState()
            ctx.addPath(path)
            ctx.setStrokeColor(CGColor(colorSpace: BackdropRenderer.colorSpace,
                                       components: [1, 1, 1, 0.22])!)
            ctx.setLineWidth(max(1, 1.25 * plan.scale))
            ctx.strokePath()
            ctx.restoreGState()
        }

        return ctx.makeImage()
    }
}
