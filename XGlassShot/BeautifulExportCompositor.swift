import AppKit
import CoreGraphics
import CoreImage

@available(macOS 12.3, *)
struct BeautifulExportCompositor {

    nonisolated enum BlurStyle: String, CaseIterable, Identifiable, Sendable {
        case gaussian
        case pixelate

        var id: Self { self }
        var label: String {
            switch self {
            case .gaussian: return "Frosted"
            case .pixelate: return "Pixelate"
            }
        }
    }

    /// A resolution-independent privacy blur rectangle in normalized top-left image space (0...1).
    nonisolated struct PrivacyBlurRect: Identifiable, Equatable, Sendable {
        let id: UUID
        var normalizedRect: CGRect
        var style: BlurStyle
        var intensity: Double

        init(
            id: UUID = UUID(),
            normalizedRect: CGRect,
            style: BlurStyle = .gaussian,
            intensity: Double = 18
        ) {
            self.id = id
            self.normalizedRect = normalizedRect.standardized
            self.style = style
            self.intensity = intensity
        }
    }

    nonisolated struct Options {
        var padding: CGFloat = 48
        var cornerRadius: CGFloat = 14
        var shadowRadius: CGFloat = 28
        var shadowOpacity: CGFloat = 0.42
        var ambientShadowEnabled: Bool = true
        var glassHighlightEnabled: Bool = true
        var filmGrainEnabled: Bool = true
        var blurRegions: [PrivacyBlurRect] = []
        var backgroundStyle: BackgroundStyle = .gradient(.studioSolar)

        nonisolated enum BackgroundStyle {
            case gradient(GradientPreset)
            case solid(NSColor)
        }

        nonisolated struct AuroraOrb {
            let center: CGPoint // normalized (0...1, top-left origin converted when drawing)
            let radius: CGFloat // fraction of max(width, height)
            let color: NSColor
        }

        nonisolated enum GradientPreset: CaseIterable, Identifiable {
            // Classic presets
            case mesh1, mesh2, mesh3, mesh4, dark, light
            // GlassCap 2.1 Studio Mesh / Aurora presets
            case studioSequoia, studioOntide, studioEmerald, studioRose, studioGlacier, studioSolar

            var id: Self { self }

            var isStudio: Bool {
                switch self {
                case .studioSequoia, .studioOntide, .studioEmerald,
                     .studioRose, .studioGlacier, .studioSolar:
                    return true
                default:
                    return false
                }
            }

            static var studioPresets: [GradientPreset] {
                [.studioRose, .studioGlacier, .studioSequoia, .studioEmerald, .studioOntide, .studioSolar]
            }

            static var classicPresets: [GradientPreset] {
                allCases.filter { !$0.isStudio }
            }

            var label: String {
                switch self {
                case .mesh1: return "Ocean"
                case .mesh2: return "Sunset"
                case .mesh3: return "Forest"
                case .mesh4: return "Aurora"
                case .dark: return "Obsidian"
                case .light: return "Cloud"
                case .studioRose: return "Morning Peach"
                case .studioGlacier: return "Mist Blue"
                case .studioSequoia: return "Sunset Glow"
                case .studioEmerald: return "Emerald Dew"
                case .studioOntide: return "Lavender Haze"
                case .studioSolar: return "Warm Ink"
                }
            }

            var colors: [NSColor] {
                switch self {
                case .mesh1:
                    return [NSColor(red: 0.05, green: 0.15, blue: 0.35, alpha: 1),
                            NSColor(red: 0.15, green: 0.35, blue: 0.65, alpha: 1)]
                case .mesh2:
                    return [NSColor(red: 0.55, green: 0.15, blue: 0.25, alpha: 1),
                            NSColor(red: 0.95, green: 0.55, blue: 0.20, alpha: 1)]
                case .mesh3:
                    return [NSColor(red: 0.05, green: 0.30, blue: 0.15, alpha: 1),
                            NSColor(red: 0.20, green: 0.55, blue: 0.35, alpha: 1)]
                case .mesh4:
                    return [NSColor(red: 0.25, green: 0.05, blue: 0.45, alpha: 1),
                            NSColor(red: 0.05, green: 0.65, blue: 0.75, alpha: 1)]
                case .dark:
                    return [NSColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1),
                            NSColor(red: 0.14, green: 0.14, blue: 0.18, alpha: 1)]
                case .light:
                    return [NSColor(red: 0.92, green: 0.94, blue: 0.98, alpha: 1),
                            NSColor(red: 0.98, green: 0.98, blue: 1.00, alpha: 1)]
                case .studioRose:
                    // Morning Peach: #FFD8BE -> #FFB5A7
                    return [NSColor(red: 1.00, green: 0.847, blue: 0.745, alpha: 1),
                            NSColor(red: 1.00, green: 0.710, blue: 0.655, alpha: 1)]
                case .studioGlacier:
                    // Mist Blue: #DCEEFB -> #B6E0FE
                    return [NSColor(red: 0.863, green: 0.933, blue: 0.984, alpha: 1),
                            NSColor(red: 0.714, green: 0.878, blue: 0.996, alpha: 1)]
                case .studioSequoia:
                    // Sunset Glow: #FFE5B4 -> #FF9E80
                    return [NSColor(red: 1.00, green: 0.898, blue: 0.706, alpha: 1),
                            NSColor(red: 1.00, green: 0.620, blue: 0.502, alpha: 1)]
                case .studioEmerald:
                    // Emerald Dew: #D8F3DC -> #95D5B2
                    return [NSColor(red: 0.847, green: 0.953, blue: 0.863, alpha: 1),
                            NSColor(red: 0.584, green: 0.835, blue: 0.698, alpha: 1)]
                case .studioOntide:
                    // Lavender Haze: #EDE7F6 -> #D1C4E9
                    return [NSColor(red: 0.929, green: 0.906, blue: 0.965, alpha: 1),
                            NSColor(red: 0.820, green: 0.769, blue: 0.914, alpha: 1)]
                case .studioSolar:
                    // Warm Ink: #1C1E26 -> #2A2D3A
                    return [NSColor(red: 0.110, green: 0.118, blue: 0.149, alpha: 1),
                            NSColor(red: 0.165, green: 0.176, blue: 0.227, alpha: 1)]
                }
            }

            var auroraOrbs: [AuroraOrb] {
                switch self {
                case .studioRose:
                    return [
                        AuroraOrb(center: CGPoint(x: 0.20, y: 0.22), radius: 0.58,
                                  color: NSColor(red: 1.00, green: 0.898, blue: 0.851, alpha: 0.52)),
                        AuroraOrb(center: CGPoint(x: 0.82, y: 0.78), radius: 0.56,
                                  color: NSColor(red: 1.00, green: 0.710, blue: 0.655, alpha: 0.42)),
                    ]
                case .studioGlacier:
                    return [
                        AuroraOrb(center: CGPoint(x: 0.22, y: 0.20), radius: 0.58,
                                  color: NSColor(red: 0.94, green: 0.98, blue: 1.00, alpha: 0.56)),
                        AuroraOrb(center: CGPoint(x: 0.80, y: 0.78), radius: 0.56,
                                  color: NSColor(red: 0.56, green: 0.82, blue: 0.99, alpha: 0.42)),
                    ]
                case .studioSequoia:
                    return [
                        AuroraOrb(center: CGPoint(x: 0.20, y: 0.22), radius: 0.56,
                                  color: NSColor(red: 1.00, green: 0.91, blue: 0.74, alpha: 0.52)),
                        AuroraOrb(center: CGPoint(x: 0.82, y: 0.76), radius: 0.58,
                                  color: NSColor(red: 1.00, green: 0.62, blue: 0.50, alpha: 0.42)),
                    ]
                case .studioEmerald:
                    return [
                        AuroraOrb(center: CGPoint(x: 0.22, y: 0.76), radius: 0.60,
                                  color: NSColor(red: 0.88, green: 0.98, blue: 0.90, alpha: 0.50)),
                        AuroraOrb(center: CGPoint(x: 0.82, y: 0.24), radius: 0.55,
                                  color: NSColor(red: 0.45, green: 0.80, blue: 0.62, alpha: 0.40)),
                    ]
                case .studioOntide:
                    return [
                        AuroraOrb(center: CGPoint(x: 0.20, y: 0.22), radius: 0.58,
                                  color: NSColor(red: 0.95, green: 0.93, blue: 0.99, alpha: 0.56)),
                        AuroraOrb(center: CGPoint(x: 0.82, y: 0.74), radius: 0.56,
                                  color: NSColor(red: 0.76, green: 0.68, blue: 0.91, alpha: 0.42)),
                    ]
                case .studioSolar:
                    return [
                        AuroraOrb(center: CGPoint(x: 0.24, y: 0.22), radius: 0.56,
                                  color: NSColor(red: 0.28, green: 0.32, blue: 0.44, alpha: 0.44)),
                        AuroraOrb(center: CGPoint(x: 0.80, y: 0.76), radius: 0.54,
                                  color: NSColor(red: 0.34, green: 0.27, blue: 0.40, alpha: 0.34)),
                    ]
                default:
                    return []
                }
            }
        }
    }

    nonisolated private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Pure CoreImage privacy blur / pixelate renderer. Zero shell-outs, 100% App Sandbox safe.
    static func applyPrivacyBlurs(to image: NSImage, regions: [PrivacyBlurRect]) -> NSImage? {
        guard !regions.isEmpty else { return image }
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        guard let outputCG = applyPrivacyBlurs(to: cgImage, regions: regions) else {
            return nil
        }
        return NSImage(cgImage: outputCG, size: NSSize(width: outputCG.width, height: outputCG.height))
    }

    nonisolated static func applyPrivacyBlurs(to cgImage: CGImage, regions: [PrivacyBlurRect]) -> CGImage? {
        guard !regions.isEmpty else { return cgImage }
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let fullBounds = CGRect(x: 0, y: 0, width: width, height: height)

        var current = CIImage(cgImage: cgImage)
        let clampedSource = current.clampedToExtent()

        for region in regions {
            let norm = region.normalizedRect
                .standardized
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !norm.isNull, norm.width > 0.002, norm.height > 0.002 else { continue }

            // Convert normalized top-left coordinates to CoreImage bottom-left pixel rect
            let pixelRect = CGRect(
                x: norm.minX * width,
                y: (1.0 - norm.maxY) * height,
                width: norm.width * width,
                height: norm.height * height
            ).integral.intersection(fullBounds)
            guard !pixelRect.isEmpty else { continue }

            let intensity = max(4.0, min(60.0, region.intensity))
            let filtered: CIImage
            switch region.style {
            case .gaussian:
                let filter = CIFilter(name: "CIGaussianBlur")
                filter?.setValue(clampedSource, forKey: kCIInputImageKey)
                filter?.setValue(intensity, forKey: kCIInputRadiusKey)
                filtered = (filter?.outputImage ?? clampedSource).cropped(to: pixelRect)
            case .pixelate:
                let scale = max(4.0, intensity * 0.9)
                let filter = CIFilter(name: "CIPixellate")
                filter?.setValue(clampedSource, forKey: kCIInputImageKey)
                filter?.setValue(scale, forKey: kCIInputScaleKey)
                filter?.setValue(CIVector(x: pixelRect.midX, y: pixelRect.midY), forKey: kCIInputCenterKey)
                filtered = (filter?.outputImage ?? clampedSource).cropped(to: pixelRect)
            }

            current = filtered.composited(over: current).cropped(to: fullBounds)
        }

        return sharedCIContext.createCGImage(current, from: fullBounds)
    }

    static func compose(image: NSImage, options: Options) -> NSImage? {
        guard let rawCG = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let result = compose(cgImage: rawCG, options: options) else { return nil }
        return NSImage(cgImage: result, size: NSSize(width: result.width, height: result.height))
    }

    nonisolated static func compose(cgImage rawCG: CGImage, options: Options) -> CGImage? {
        let cgImage: CGImage
        if !options.blurRegions.isEmpty,
           let blurred = applyPrivacyBlurs(to: rawCG, regions: options.blurRegions) {
            cgImage = blurred
        } else {
            cgImage = rawCG
        }
        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        let pad = max(0, options.padding)
        let canvasW = max(1, srcW + pad * 2)
        let canvasH = max(1, srcH + pad * 2)

        guard let ctx = CGContext(
            data: nil, width: Int(canvasW), height: Int(canvasH),
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        let canvasRect = CGRect(x: 0, y: 0, width: canvasW, height: canvasH)
        let imageRect = CGRect(x: pad, y: pad, width: srcW, height: srcH)

        // 1. Backdrop (multi-stop gradient + optional Studio aurora orbs)
        switch options.backgroundStyle {
        case .gradient(let preset):
            drawGradient(in: ctx, rect: canvasRect, colors: preset.colors)
            if !preset.auroraOrbs.isEmpty {
                drawAuroraOrbs(in: ctx, rect: canvasRect, orbs: preset.auroraOrbs)
            }
        case .solid(let color):
            ctx.setFillColor(color.cgColor)
            ctx.fill(canvasRect)
        }

        // 2. Subtle anti-banding film grain over backdrop
        if options.filmGrainEnabled, let grainTile = makeNoiseTile() {
            ctx.saveGState()
            ctx.setAlpha(0.032)
            ctx.setBlendMode(.overlay)
            ctx.draw(grainTile, in: CGRect(x: 0, y: 0, width: grainTile.width, height: grainTile.height), byTiling: true)
            ctx.restoreGState()
        }

        let corner = min(options.cornerRadius, min(srcW, srcH) * 0.5)
        let roundedPath = CGPath(
            roundedRect: imageRect,
            cornerWidth: corner,
            cornerHeight: corner,
            transform: nil
        )

        // 3. Multi-layered realistic ambient drop shadow
        if options.shadowOpacity > 0 && options.shadowRadius > 0 {
            if options.ambientShadowEnabled {
                // Layer A: Wide soft ambient elevation shadow
                ctx.saveGState()
                let wideBlur = options.shadowRadius * 1.45
                let wideColor = NSColor.black.withAlphaComponent(min(0.65, options.shadowOpacity * 0.62)).cgColor
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -options.shadowRadius * 0.42),
                    blur: wideBlur,
                    color: wideColor
                )
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.addPath(roundedPath)
                ctx.fillPath()
                ctx.restoreGState()

                // Layer B: Tight contact shadow for crisp floating depth
                ctx.saveGState()
                let tightBlur = max(4, options.shadowRadius * 0.36)
                let tightColor = NSColor.black.withAlphaComponent(min(0.70, options.shadowOpacity * 0.55)).cgColor
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -4),
                    blur: tightBlur,
                    color: tightColor
                )
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.addPath(roundedPath)
                ctx.fillPath()
                ctx.restoreGState()
            } else {
                ctx.saveGState()
                let shadowColor = NSColor.black.withAlphaComponent(options.shadowOpacity).cgColor
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -options.shadowRadius * 0.3),
                    blur: options.shadowRadius,
                    color: shadowColor
                )
                ctx.setFillColor(NSColor.black.cgColor)
                ctx.addPath(roundedPath)
                ctx.fillPath()
                ctx.restoreGState()
            }
        }

        // 4. Clipped screenshot content
        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.clip()
        ctx.draw(cgImage, in: imageRect)
        ctx.restoreGState()

        // 5. Crisp inner hairline glass highlight border
        if options.glassHighlightEnabled && corner >= 0 {
            ctx.saveGState()
            let insetRect = imageRect.insetBy(dx: 0.75, dy: 0.75)
            let insetCorner = max(0, corner - 0.75)
            let strokePath = CGPath(
                roundedRect: insetRect,
                cornerWidth: insetCorner,
                cornerHeight: insetCorner,
                transform: nil
            )
            ctx.addPath(strokePath)
            ctx.setLineWidth(1.5)
            ctx.replacePathWithStrokedPath()
            ctx.clip()

            if let borderGrad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [
                    NSColor.white.withAlphaComponent(0.42).cgColor,
                    NSColor.white.withAlphaComponent(0.14).cgColor,
                    NSColor.white.withAlphaComponent(0.06).cgColor,
                ] as CFArray,
                locations: [0.0, 0.45, 1.0]
            ) {
                ctx.drawLinearGradient(
                    borderGrad,
                    start: CGPoint(x: insetRect.midX, y: insetRect.maxY),
                    end: CGPoint(x: insetRect.midX, y: insetRect.minY),
                    options: []
                )
            }
            ctx.restoreGState()
        }

        return ctx.makeImage()
    }

    nonisolated private static func drawGradient(in ctx: CGContext, rect: CGRect, colors: [NSColor]) {
        guard colors.count >= 2,
              let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors.map(\.cgColor) as CFArray,
                locations: nil
              ) else { return }
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    nonisolated private static func drawAuroraOrbs(in ctx: CGContext, rect: CGRect, orbs: [Options.AuroraOrb]) {
        let baseDim = max(rect.width, rect.height)
        for orb in orbs {
            let center = CGPoint(
                x: rect.minX + orb.center.x * rect.width,
                y: rect.minY + (1.0 - orb.center.y) * rect.height
            )
            let radius = max(1, orb.radius * baseDim)
            let clearColor = orb.color.withAlphaComponent(0)
            guard let grad = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [orb.color.cgColor, clearColor.cgColor] as CFArray,
                locations: [0.0, 1.0]
            ) else { continue }
            ctx.saveGState()
            ctx.drawRadialGradient(
                grad,
                startCenter: center,
                startRadius: 0,
                endCenter: center,
                endRadius: radius,
                options: [.drawsAfterEndLocation]
            )
            ctx.restoreGState()
        }
    }

    /// Deterministic lightweight 64x64 monochrome noise tile for anti-banding grain.
    nonisolated private static func makeNoiseTile() -> CGImage? {
        let dim = 64
        var pixels = [UInt8](repeating: 255, count: dim * dim * 4)
        var state: UInt32 = 0x9E37_79B9
        for i in 0..<(dim * dim) {
            state = state &* 1_664_525 &+ 1_013_904_223
            let v = UInt8((state >> 24) & 0xFF)
            let idx = i * 4
            pixels[idx] = v
            pixels[idx + 1] = v
            pixels[idx + 2] = v
            pixels[idx + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: dim,
            height: dim,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: dim * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    /// Returns the backing CGImage pixel dimensions (matching `compose` padding units),
    /// falling back to `image.size` when no CGImage representation is available.
    static func pixelSize(of image: NSImage) -> CGSize {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return CGSize(width: cgImage.width, height: cgImage.height)
        }
        return image.size
    }

    /// Maps a drag rectangle in the preview canvas view into normalized [0, 1] coordinates
    /// relative to the inner screenshot using pixel-space dimensions matching `compose`.
    nonisolated static func mapCanvasRectToImageNormalized(
        _ rectInView: CGRect,
        canvasImageFrame: CGRect,
        sourcePixelSize: CGSize,
        padding: CGFloat
    ) -> CGRect? {
        let totalW = sourcePixelSize.width + padding * 2
        let totalH = sourcePixelSize.height + padding * 2
        guard totalW > 0, totalH > 0, canvasImageFrame.width > 0, canvasImageFrame.height > 0 else { return nil }

        let innerFrame = CGRect(
            x: canvasImageFrame.minX + (padding / totalW) * canvasImageFrame.width,
            y: canvasImageFrame.minY + (padding / totalH) * canvasImageFrame.height,
            width: (sourcePixelSize.width / totalW) * canvasImageFrame.width,
            height: (sourcePixelSize.height / totalH) * canvasImageFrame.height
        )
        let clipped = rectInView.intersection(innerFrame)
        guard !clipped.isNull, clipped.width > 6, clipped.height > 6 else { return nil }

        return CGRect(
            x: (clipped.minX - innerFrame.minX) / innerFrame.width,
            y: (clipped.minY - innerFrame.minY) / innerFrame.height,
            width: clipped.width / innerFrame.width,
            height: clipped.height / innerFrame.height
        )
    }
}
