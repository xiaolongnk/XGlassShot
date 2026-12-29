import Foundation
import CoreGraphics
import CoreText
import AppKit

// MARK: - Public annotation model

nonisolated enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case rectangle
    case ellipse
    case arrow
    case line
    case freehand
    case text
    case mosaic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .arrow: return "Arrow"
        case .line: return "Line"
        case .freehand: return "Freehand Pen"
        case .text: return "Text"
        case .mosaic: return "Mosaic"
        }
    }

    var symbolName: String {
        switch self {
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .freehand: return "pencil.tip"
        case .text: return "textformat"
        case .mosaic: return "square.grid.3x3.fill"
        }
    }

    /// 1-based keyboard shortcut number.
    var shortcutNumber: Int {
        switch self {
        case .rectangle: return 1
        case .ellipse: return 2
        case .arrow: return 3
        case .freehand: return 4
        case .text: return 5
        case .mosaic: return 6
        case .line: return 7
        }
    }

    var helpText: String {
        ShortcutTooltipFormatter.tooltip(title: title, shortcut: "\(shortcutNumber)")
    }
}

nonisolated enum AnnotationColor: String, CaseIterable, Identifiable, Sendable {
    case red
    case amber
    case blue
    case green
    case white
    case black

    var id: String { rawValue }

    var title: String {
        switch self {
        case .red: return "Red (#FF3B30)"
        case .amber: return "Amber (#FF9500)"
        case .blue: return "Blue (#007AFF)"
        case .green: return "Green (#34C759)"
        case .white: return "White (#FFFFFF)"
        case .black: return "Black (#1C1C1E)"
        }
    }

    var redComponent: CGFloat {
        switch self {
        case .red: return 1.0
        case .amber: return 1.0
        case .blue: return 0.0
        case .green: return 0.204
        case .white: return 1.0
        case .black: return 0.11
        }
    }

    var greenComponent: CGFloat {
        switch self {
        case .red: return 0.231
        case .amber: return 0.584
        case .blue: return 0.478
        case .green: return 0.78
        case .white: return 1.0
        case .black: return 0.11
        }
    }

    var blueComponent: CGFloat {
        switch self {
        case .red: return 0.188
        case .amber: return 0.0
        case .blue: return 1.0
        case .green: return 0.349
        case .white: return 1.0
        case .black: return 0.118
        }
    }

    var cgColor: CGColor {
        CGColor(red: redComponent, green: greenComponent, blue: blueComponent, alpha: 1.0)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: redComponent, green: greenComponent, blue: blueComponent, alpha: 1.0)
    }
}

nonisolated enum AnnotationStrokeWidth: CGFloat, CaseIterable, Identifiable, Sendable {
    case thin = 2.5
    case medium = 4.0
    case thick = 6.5

    var id: CGFloat { rawValue }

    var title: String {
        switch self {
        case .thin: return "Thin (2.5pt)"
        case .medium: return "Medium (4pt)"
        case .thick: return "Thick (6.5pt)"
        }
    }
}

nonisolated enum AnnotationDefaults {
    static let textFontSize: CGFloat = 18
    static let mosaicBlockSize: CGFloat = 16
}

/// Strongly-typed annotation model. All coordinates are points relative to the
/// selection rectangle's top-left corner (0, 0 = top-left of selection).
nonisolated enum CaptureAnnotation: Equatable, Sendable {
    case rectangle(rect: CGRect, color: AnnotationColor, lineWidth: CGFloat)
    case ellipse(rect: CGRect, color: AnnotationColor, lineWidth: CGFloat)
    case arrow(start: CGPoint, end: CGPoint, color: AnnotationColor, lineWidth: CGFloat)
    case line(start: CGPoint, end: CGPoint, color: AnnotationColor, lineWidth: CGFloat)
    case freehand(points: [CGPoint], color: AnnotationColor, lineWidth: CGFloat)
    case text(origin: CGPoint, text: String, color: AnnotationColor, fontSize: CGFloat)
    case mosaic(rect: CGRect, blockSize: CGFloat)
}

// MARK: - Post-capture collapsible annotation state (normalized [0, 1] image space)

nonisolated struct PostCaptureAnnotationState: Equatable, Sendable {
    static let supportedTools: [AnnotationTool] = [.arrow, .line, .rectangle, .ellipse, .freehand, .text]

    var isOpen = false
    var annotations: [CaptureAnnotation] = []
    var selectedTool: AnnotationTool = .arrow
    var selectedColor: AnnotationColor = .red
    var strokeWidth: CGFloat = AnnotationStrokeWidth.medium.rawValue

    var canUndo: Bool { !annotations.isEmpty }
    var canClear: Bool { !annotations.isEmpty }
    var hasAnnotations: Bool { !annotations.isEmpty }

    mutating func toggleOpen() {
        isOpen.toggle()
    }

    mutating func close() {
        isOpen = false
    }

    mutating func select(tool: AnnotationTool) {
        guard Self.supportedTools.contains(tool) else { return }
        selectedTool = tool
    }

    mutating func select(color: AnnotationColor) {
        selectedColor = color
    }

    mutating func setStrokeWidth(_ width: CGFloat) {
        strokeWidth = width
    }

    mutating func add(_ annotation: CaptureAnnotation) {
        annotations.append(annotation)
    }

    @discardableResult
    mutating func undo() -> CaptureAnnotation? {
        annotations.popLast()
    }

    mutating func clear() {
        annotations.removeAll()
    }

    /// Maps a point in a rendered SwiftUI view frame into clamped normalized `[0, 1]` image space.
    static func normalizedPoint(_ point: CGPoint, in imageRect: CGRect) -> CGPoint {
        guard imageRect.width > 0, imageRect.height > 0 else { return .zero }
        let x = min(max((point.x - imageRect.minX) / imageRect.width, 0), 1)
        let y = min(max((point.y - imageRect.minY) / imageRect.height, 0), 1)
        return CGPoint(x: x, y: y)
    }

    /// Computes the aspect-fit rectangle of `imageSize` inside `containerSize`.
    static func fittedImageRect(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              containerSize.width > 0, containerSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: (containerSize.width - w) / 2,
            y: (containerSize.height - h) / 2,
            width: w,
            height: h
        )
    }

    /// Converts normalized `[0, 1]` annotations into pixel/point coordinates for `targetSize`.
    static func denormalized(
        _ annotations: [CaptureAnnotation],
        for targetSize: CGSize,
        lineWidthScale: CGFloat = 1.0
    ) -> [CaptureAnnotation] {
        let w = targetSize.width
        let h = targetSize.height
        let lwScale = max(0.5, lineWidthScale)
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: p.y * h) }
        func rc(_ r: CGRect) -> CGRect {
            let s = r.standardized
            return CGRect(x: s.minX * w, y: s.minY * h, width: s.width * w, height: s.height * h)
        }
        return annotations.map { ann in
            switch ann {
            case .rectangle(let rect, let color, let lineWidth):
                return .rectangle(rect: rc(rect), color: color, lineWidth: lineWidth * lwScale)
            case .ellipse(let rect, let color, let lineWidth):
                return .ellipse(rect: rc(rect), color: color, lineWidth: lineWidth * lwScale)
            case .arrow(let start, let end, let color, let lineWidth):
                return .arrow(start: pt(start), end: pt(end), color: color, lineWidth: lineWidth * lwScale)
            case .line(let start, let end, let color, let lineWidth):
                return .line(start: pt(start), end: pt(end), color: color, lineWidth: lineWidth * lwScale)
            case .freehand(let points, let color, let lineWidth):
                return .freehand(points: points.map(pt), color: color, lineWidth: lineWidth * lwScale)
            case .text(let origin, let text, let color, let fontSize):
                return .text(origin: pt(origin), text: text, color: color, fontSize: fontSize * lwScale)
            case .mosaic(let rect, let blockSize):
                return .mosaic(rect: rc(rect), blockSize: blockSize * lwScale)
            }
        }
    }
}

// MARK: - Editor state (pure, unit-testable)

nonisolated struct AnnotationEditorState: Equatable, Sendable {
    var annotations: [CaptureAnnotation] = []
    var selectedTool: AnnotationTool?
    var selectedColor: AnnotationColor = .red
    var strokeWidth: CGFloat = AnnotationStrokeWidth.medium.rawValue

    var canUndo: Bool { !annotations.isEmpty }
    var canClear: Bool { !annotations.isEmpty }

    mutating func add(_ annotation: CaptureAnnotation) {
        annotations.append(annotation)
    }

    @discardableResult
    mutating func undo() -> CaptureAnnotation? {
        annotations.popLast()
    }

    mutating func clear() {
        annotations.removeAll()
    }

    mutating func toggleTool(_ tool: AnnotationTool) {
        selectedTool = selectedTool == tool ? nil : tool
    }

    mutating func select(color: AnnotationColor) {
        selectedColor = color
    }

    mutating func setStrokeWidth(_ width: CGFloat) {
        strokeWidth = width
    }
}

// MARK: - Post-capture annotation preferences & focus mode

nonisolated enum PostCaptureAnnotationPreferences {
    static let lastToolKey = "xglassshot.annotation.lastTool"
    static let lastColorKey = "xglassshot.annotation.lastColor"
    static let lastStrokeWidthKey = "xglassshot.annotation.lastStrokeWidth"

    static func restoredState(from defaults: UserDefaults = .standard) -> PostCaptureAnnotationState {
        var state = PostCaptureAnnotationState()
        if let rawTool = defaults.string(forKey: lastToolKey),
           let tool = AnnotationTool(rawValue: rawTool),
           PostCaptureAnnotationState.supportedTools.contains(tool) {
            state.selectedTool = tool
        }
        if let rawColor = defaults.string(forKey: lastColorKey),
           let color = AnnotationColor(rawValue: rawColor) {
            state.selectedColor = color
        }
        if defaults.object(forKey: lastStrokeWidthKey) != nil {
            let rawWidth = defaults.double(forKey: lastStrokeWidthKey)
            if let width = AnnotationStrokeWidth.allCases.first(where: { abs(Double($0.rawValue) - rawWidth) < 0.01 }) {
                state.strokeWidth = width.rawValue
            }
        }
        return state
    }

    static func save(tool: AnnotationTool, to defaults: UserDefaults = .standard) {
        guard PostCaptureAnnotationState.supportedTools.contains(tool) else { return }
        defaults.set(tool.rawValue, forKey: lastToolKey)
    }

    static func save(color: AnnotationColor, to defaults: UserDefaults = .standard) {
        defaults.set(color.rawValue, forKey: lastColorKey)
    }

    static func save(strokeWidth: CGFloat, to defaults: UserDefaults = .standard) {
        guard AnnotationStrokeWidth.allCases.contains(where: { abs($0.rawValue - strokeWidth) < 0.01 }) else { return }
        defaults.set(Double(strokeWidth), forKey: lastStrokeWidthKey)
    }
}

/// Snapshots left/right sidebar visibility on entering annotation mode, collapses both
/// for a full-width canvas, and restores the exact pre-annotation state on exit.
nonisolated struct AnnotationFocusSidebarState: Equatable, Sendable {
    private(set) var savedHistoryOpen: Bool?
    private(set) var savedClipboardOpen: Bool?

    var hasSnapshot: Bool { savedHistoryOpen != nil || savedClipboardOpen != nil }

    mutating func enter(historyOpen: inout Bool, clipboardOpen: inout Bool) {
        if !hasSnapshot {
            savedHistoryOpen = historyOpen
            savedClipboardOpen = clipboardOpen
        }
        historyOpen = false
        clipboardOpen = false
    }

    mutating func exit(historyOpen: inout Bool, clipboardOpen: inout Bool) {
        if let savedHistoryOpen { historyOpen = savedHistoryOpen }
        if let savedClipboardOpen { clipboardOpen = savedClipboardOpen }
        savedHistoryOpen = nil
        savedClipboardOpen = nil
    }
}

// MARK: - Floating toolbar placement

nonisolated enum AnnotationToolbarLayout {
    static let preferredSize = CGSize(width: 632, height: 44)
    static let margin: CGFloat = 10

    /// Pure placement computation. Normally sits ~10pt below the selection,
    /// flips above when near the bottom edge, and falls back to the inside
    /// bottom edge for a full-height/full-screen selection.
    static func frame(
        for selectionRect: CGRect,
        screenBounds: CGRect,
        toolbarSize: CGSize = preferredSize,
        margin: CGFloat = margin
    ) -> CGRect {
        let minX = screenBounds.minX + margin
        let maxX = max(minX, screenBounds.maxX - margin - toolbarSize.width)
        let centeredX = selectionRect.midX - toolbarSize.width / 2
        let x = min(max(centeredX, minX), maxX)

        let belowY = selectionRect.maxY + margin
        let bottomLimit = screenBounds.maxY - margin - toolbarSize.height
        let topLimit = screenBounds.minY + margin

        let y: CGFloat
        if belowY <= bottomLimit {
            y = belowY
        } else {
            let aboveY = selectionRect.minY - margin - toolbarSize.height
            if aboveY >= topLimit {
                y = aboveY
            } else {
                let insideBottom = selectionRect.maxY - margin - toolbarSize.height
                y = min(max(insideBottom, topLimit), max(topLimit, bottomLimit))
            }
        }

        return CGRect(x: x, y: y, width: toolbarSize.width, height: toolbarSize.height)
    }
}

// MARK: - Arrow geometry

nonisolated struct AnnotationArrowGeometry: Equatable, Sendable {
    let shaftEnd: CGPoint
    let tip: CGPoint
    let baseLeft: CGPoint
    let baseRight: CGPoint
}

extension CaptureAnnotationRenderer {
    /// Computes arrow shaft end and triangular head in the same coordinate
    /// units as the inputs (either selection points or scaled pixels).
    nonisolated static func arrowGeometry(start: CGPoint, end: CGPoint, lineWidth: CGFloat) -> AnnotationArrowGeometry? {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = hypot(dx, dy)
        guard distance > 0.001 else { return nil }
        let unitX = dx / distance
        let unitY = dy / distance
        let perpendicularX = -unitY
        let perpendicularY = unitX

        let headLength = min(distance, max(lineWidth * 4.0, 10.0))
        let headHalfWidth = max(lineWidth * 1.6, 4.5)
        let baseCenter = CGPoint(x: end.x - unitX * headLength, y: end.y - unitY * headLength)
        let shaftEnd = CGPoint(
            x: baseCenter.x + unitX * min(lineWidth * 0.5, headLength * 0.5),
            y: baseCenter.y + unitY * min(lineWidth * 0.5, headLength * 0.5)
        )
        return AnnotationArrowGeometry(
            shaftEnd: shaftEnd,
            tip: end,
            baseLeft: CGPoint(x: baseCenter.x + perpendicularX * headHalfWidth,
                              y: baseCenter.y + perpendicularY * headHalfWidth),
            baseRight: CGPoint(x: baseCenter.x - perpendicularX * headHalfWidth,
                               y: baseCenter.y - perpendicularY * headHalfWidth)
        )
    }
}

// MARK: - CoreGraphics burn-in renderer

nonisolated enum CaptureAnnotationRenderer {
    /// Renders annotations in order onto a copy of `image`. Annotation
    /// coordinates are selection-relative points scaled by `scaleFactor`.
    static func render(annotations: [CaptureAnnotation], onto image: CGImage, scaleFactor: CGFloat) -> CGImage {
        guard !annotations.isEmpty, scaleFactor > 0 else { return image }
        let width = image.width
        let height = image.height
        let fullBounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return image }

        context.interpolationQuality = .high
        context.draw(image, in: fullBounds)

        let scale = scaleFactor
        let imageHeight = CGFloat(height)

        for annotation in annotations {
            switch annotation {
            case .rectangle(let rect, let color, let lineWidth):
                let scaled = flipped(rect.standardized, scale: scale, height: imageHeight)
                context.saveGState()
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(max(1, lineWidth * scale))
                context.setLineJoin(.round)
                context.addPath(CGPath(rect: scaled, transform: nil))
                context.strokePath()
                context.restoreGState()

            case .ellipse(let rect, let color, let lineWidth):
                let scaled = flipped(rect.standardized, scale: scale, height: imageHeight)
                context.saveGState()
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(max(1, lineWidth * scale))
                context.strokeEllipse(in: scaled)
                context.restoreGState()

            case .arrow(let start, let end, let color, let lineWidth):
                let scaledStart = flipped(start, scale: scale, height: imageHeight)
                let scaledEnd = flipped(end, scale: scale, height: imageHeight)
                let scaledWidth = max(1, lineWidth * scale)
                guard let geometry = arrowGeometry(start: scaledStart, end: scaledEnd, lineWidth: scaledWidth) else { continue }
                context.saveGState()
                context.setStrokeColor(color.cgColor)
                context.setFillColor(color.cgColor)
                context.setLineWidth(scaledWidth)
                context.setLineCap(.round)
                context.move(to: scaledStart)
                context.addLine(to: geometry.shaftEnd)
                context.strokePath()
                context.move(to: geometry.tip)
                context.addLine(to: geometry.baseLeft)
                context.addLine(to: geometry.baseRight)
                context.closePath()
                context.fillPath()
                context.restoreGState()

            case .line(let start, let end, let color, let lineWidth):
                let scaledStart = flipped(start, scale: scale, height: imageHeight)
                let scaledEnd = flipped(end, scale: scale, height: imageHeight)
                let scaledWidth = max(1, lineWidth * scale)
                context.saveGState()
                context.setStrokeColor(color.cgColor)
                context.setLineWidth(scaledWidth)
                context.setLineCap(.round)
                context.move(to: scaledStart)
                context.addLine(to: scaledEnd)
                context.strokePath()
                context.restoreGState()

            case .freehand(let points, let color, let lineWidth):
                guard let first = points.first else { continue }
                let scaledWidth = max(1, lineWidth * scale)
                let scaledPoints = points.map { flipped($0, scale: scale, height: imageHeight) }
                context.saveGState()
                context.setStrokeColor(color.cgColor)
                context.setFillColor(color.cgColor)
                context.setLineWidth(scaledWidth)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                if scaledPoints.count == 1 {
                    let center = flipped(first, scale: scale, height: imageHeight)
                    let radius = scaledWidth / 2
                    context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                                   width: scaledWidth, height: scaledWidth))
                } else {
                    let path = CGMutablePath()
                    path.move(to: scaledPoints[0])
                    if scaledPoints.count == 2 {
                        path.addLine(to: scaledPoints[1])
                    } else {
                        for index in 1..<(scaledPoints.count - 1) {
                            let current = scaledPoints[index]
                            let next = scaledPoints[index + 1]
                            let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
                            path.addQuadCurve(to: mid, control: current)
                        }
                        path.addLine(to: scaledPoints[scaledPoints.count - 1])
                    }
                    context.addPath(path)
                    context.strokePath()
                }
                context.restoreGState()

            case .text(let origin, let text, let color, let fontSize):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                drawText(trimmed, origin: origin, color: color, fontSize: fontSize,
                         scale: scale, imageHeight: imageHeight, in: context)

            case .mosaic(let rect, let blockSize):
                let topLeftPixelRect = CGRect(
                    x: rect.standardized.minX * scale,
                    y: rect.standardized.minY * scale,
                    width: rect.standardized.width * scale,
                    height: rect.standardized.height * scale
                )
                let clipped = topLeftPixelRect.intersection(CGRect(x: 0, y: 0, width: width, height: height)).integral
                guard clipped.width >= 1, clipped.height >= 1,
                      let pixelated = pixelatedRegion(from: image, topLeftPixelRect: clipped,
                                                      blockSize: max(1, blockSize * scale)) else { continue }
                let cgRect = CGRect(x: clipped.minX, y: imageHeight - clipped.maxY,
                                    width: clipped.width, height: clipped.height)
                context.saveGState()
                context.interpolationQuality = .none
                context.draw(pixelated, in: cgRect)
                context.restoreGState()
            }
        }

        return context.makeImage() ?? image
    }

    /// Bakes normalized `[0, 1]` annotations onto `image` at full native pixel resolution.
    static func renderNormalized(annotations: [CaptureAnnotation], onto image: CGImage) -> CGImage {
        guard !annotations.isEmpty else { return image }
        let pixelSize = CGSize(width: image.width, height: image.height)
        // Reference 800pt width keeps stroke weights visually consistent across 1x/2x/4K screenshots.
        let widthScale = max(1.0, min(pixelSize.width, pixelSize.height) / 600.0)
        let scaled = PostCaptureAnnotationState.denormalized(
            annotations,
            for: pixelSize,
            lineWidthScale: widthScale
        )
        return render(annotations: scaled, onto: image, scaleFactor: 1.0)
    }

    /// Atomically writes `image` to `url` matching its file extension (PNG or JPEG).
    static func writeAnnotatedImage(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        let ext = url.pathExtension.lowercased()
        let data: Data?
        if ext == "jpg" || ext == "jpeg" {
            data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.94])
        } else {
            data = rep.representation(using: .png, properties: [:])
        }
        guard let encoded = data else {
            throw NSError(domain: "XGlassShotAnnotation", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Failed to encode annotated image."])
        }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".glasscap-ann-\(UUID().uuidString).\(ext.isEmpty ? "png" : ext)")
        try encoded.write(to: temp, options: .atomic)
        defer { try? FileManager.default.removeItem(at: temp) }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
    }

    /// Downsamples then nearest-neighbor upscales a region of `image`.
    /// `topLeftPixelRect` uses image pixel coordinates with a top-left origin.
    static func pixelatedRegion(
        from image: CGImage,
        topLeftPixelRect: CGRect,
        blockSize: CGFloat
    ) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let clipped = topLeftPixelRect.intersection(bounds).integral
        guard clipped.width >= 1, clipped.height >= 1 else { return nil }

        // CGImage.cropping uses a top-left pixel origin, matching `topLeftPixelRect`.
        guard let cropped = image.cropping(to: clipped) else { return nil }

        let block = max(1, blockSize)
        let smallWidth = max(1, Int(round(clipped.width / block)))
        let smallHeight = max(1, Int(round(clipped.height / block)))
        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue

        guard let smallContext = CGContext(
            data: nil, width: smallWidth, height: smallHeight,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: bitmapInfo
        ) else { return nil }
        smallContext.interpolationQuality = .high
        smallContext.draw(cropped, in: CGRect(x: 0, y: 0, width: smallWidth, height: smallHeight))
        guard let smallImage = smallContext.makeImage() else { return nil }

        let outputWidth = max(1, Int(clipped.width))
        let outputHeight = max(1, Int(clipped.height))
        guard let outputContext = CGContext(
            data: nil, width: outputWidth, height: outputHeight,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: bitmapInfo
        ) else { return nil }
        outputContext.interpolationQuality = .none
        outputContext.draw(smallImage, in: CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight))
        return outputContext.makeImage()
    }

    private static func flipped(_ point: CGPoint, scale: CGFloat, height: CGFloat) -> CGPoint {
        CGPoint(x: point.x * scale, y: height - point.y * scale)
    }

    private static func flipped(_ rect: CGRect, scale: CGFloat, height: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX * scale,
            y: height - rect.maxY * scale,
            width: max(0, rect.width * scale),
            height: max(0, rect.height * scale)
        )
    }

    private static func drawText(
        _ text: String,
        origin: CGPoint,
        color: AnnotationColor,
        fontSize: CGFloat,
        scale: CGFloat,
        imageHeight: CGFloat,
        in context: CGContext
    ) {
        let scaledFontSize = max(1, fontSize * scale)
        let font = NSFont.systemFont(ofSize: scaledFontSize, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color.nsColor
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let textWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let paddingX = 6 * scale
        let paddingY = 3 * scale
        let pillWidth = textWidth + paddingX * 2
        let pillHeight = ascent + descent + paddingY * 2
        let pillTopLeft = CGPoint(x: origin.x * scale, y: origin.y * scale)
        let pillRect = CGRect(
            x: pillTopLeft.x,
            y: imageHeight - pillTopLeft.y - pillHeight,
            width: pillWidth,
            height: pillHeight
        )

        context.saveGState()
        let corner = min(6 * scale, pillHeight / 2)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        context.setFillColor(NSColor.black.withAlphaComponent(0.58).cgColor)
        context.addPath(pillPath)
        context.fillPath()
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
        context.setLineWidth(max(1, scale))
        context.addPath(pillPath)
        context.strokePath()

        context.textMatrix = .identity
        context.textPosition = CGPoint(
            x: pillTopLeft.x + paddingX,
            y: imageHeight - pillTopLeft.y - paddingY - ascent
        )
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
