import SwiftUI
import AppKit

extension AnnotationColor {
    var swiftUIColor: Color {
        Color(.sRGB, red: Double(redComponent), green: Double(greenComponent), blue: Double(blueComponent), opacity: 1)
    }
}

// MARK: - Live annotation previews

struct AnnotationPreviewLayer: View {
    let annotations: [CaptureAnnotation]
    let selectionRect: CGRect
    let snapshot: CGImage?
    let screenSize: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            AnnotationVectorCanvas(annotations: annotations, selectionRect: selectionRect)
                .frame(width: screenSize.width, height: screenSize.height)

            ForEach(Array(annotations.enumerated()), id: \.offset) { _, annotation in
                switch annotation {
                case .text(let origin, let text, let color, let fontSize):
                    AnnotationTextBadge(text: text, color: color, fontSize: fontSize)
                        .offset(
                            x: selectionRect.minX + origin.x,
                            y: selectionRect.minY + origin.y
                        )
                case .mosaic(let rect, let blockSize):
                    MosaicPreview(
                        rect: rect,
                        selectionRect: selectionRect,
                        snapshot: snapshot,
                        screenSize: screenSize,
                        blockSize: blockSize
                    )
                default:
                    EmptyView()
                }
            }
        }
        .frame(width: screenSize.width, height: screenSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

struct AnnotationVectorCanvas: View {
    let annotations: [CaptureAnnotation]
    let selectionRect: CGRect

    var body: some View {
        Canvas { context, _ in
            let origin = selectionRect.origin
            for annotation in annotations {
                switch annotation {
                case .rectangle(let rect, let color, let lineWidth):
                    let r = CGRect(x: origin.x + rect.minX, y: origin.y + rect.minY,
                                   width: rect.width, height: rect.height)
                    context.stroke(
                        Path(r),
                        with: .color(color.swiftUIColor),
                        style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round)
                    )

                case .ellipse(let rect, let color, let lineWidth):
                    let r = CGRect(x: origin.x + rect.minX, y: origin.y + rect.minY,
                                   width: rect.width, height: rect.height)
                    context.stroke(
                        Path(ellipseIn: r),
                        with: .color(color.swiftUIColor),
                        style: StrokeStyle(lineWidth: lineWidth)
                    )

                case .arrow(let start, let end, let color, let lineWidth):
                    let s = CGPoint(x: origin.x + start.x, y: origin.y + start.y)
                    let e = CGPoint(x: origin.x + end.x, y: origin.y + end.y)
                    guard let geometry = CaptureAnnotationRenderer.arrowGeometry(start: s, end: e, lineWidth: lineWidth) else { continue }
                    var shaft = Path()
                    shaft.move(to: s)
                    shaft.addLine(to: geometry.shaftEnd)
                    context.stroke(
                        shaft,
                        with: .color(color.swiftUIColor),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    var head = Path()
                    head.move(to: geometry.tip)
                    head.addLine(to: geometry.baseLeft)
                    head.addLine(to: geometry.baseRight)
                    head.closeSubpath()
                    context.fill(head, with: .color(color.swiftUIColor))

                case .line(let start, let end, let color, let lineWidth):
                    let s = CGPoint(x: origin.x + start.x, y: origin.y + start.y)
                    let e = CGPoint(x: origin.x + end.x, y: origin.y + end.y)
                    var path = Path()
                    path.move(to: s)
                    path.addLine(to: e)
                    context.stroke(
                        path,
                        with: .color(color.swiftUIColor),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )

                case .freehand(let points, let color, let lineWidth):
                    guard let first = points.first else { continue }
                    let translated = points.map { CGPoint(x: origin.x + $0.x, y: origin.y + $0.y) }
                    if translated.count == 1 {
                        let radius = lineWidth / 2
                        let dot = CGRect(x: first.x + origin.x - radius, y: first.y + origin.y - radius,
                                         width: lineWidth, height: lineWidth)
                        context.fill(Path(ellipseIn: dot), with: .color(color.swiftUIColor))
                    } else {
                        var path = Path()
                        path.move(to: translated[0])
                        if translated.count == 2 {
                            path.addLine(to: translated[1])
                        } else {
                            for index in 1..<(translated.count - 1) {
                                let current = translated[index]
                                let next = translated[index + 1]
                                let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
                                path.addQuadCurve(to: mid, control: current)
                            }
                            path.addLine(to: translated[translated.count - 1])
                        }
                        context.stroke(
                            path,
                            with: .color(color.swiftUIColor),
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                        )
                    }

                default:
                    break
                }
            }
        }
    }
}

struct AnnotationTextBadge: View {
    let text: String
    let color: AnnotationColor
    let fontSize: CGFloat

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(color.swiftUIColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.58))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            )
            .fixedSize()
    }
}

struct MosaicPreview: View {
    let rect: CGRect
    let selectionRect: CGRect
    let snapshot: CGImage?
    let screenSize: CGSize
    let blockSize: CGFloat

    var body: some View {
        Group {
            if let pixelated = pixelatedImage {
                Image(decorative: pixelated, scale: 1)
                    .resizable()
                    .interpolation(.none)
            } else {
                CheckerboardPreview()
            }
        }
        .frame(width: max(1, rect.width), height: max(1, rect.height))
        .position(
            x: selectionRect.minX + rect.midX,
            y: selectionRect.minY + rect.midY
        )
    }

    private var pixelatedImage: CGImage? {
        guard let snapshot, screenSize.width > 0, screenSize.height > 0 else { return nil }
        let scaleX = CGFloat(snapshot.width) / screenSize.width
        let scaleY = CGFloat(snapshot.height) / screenSize.height
        let pixelRect = CGRect(
            x: (selectionRect.minX + rect.minX) * scaleX,
            y: (selectionRect.minY + rect.minY) * scaleY,
            width: rect.width * scaleX,
            height: rect.height * scaleY
        )
        let blockPixels = blockSize * (scaleX + scaleY) / 2
        return CaptureAnnotationRenderer.pixelatedRegion(
            from: snapshot,
            topLeftPixelRect: pixelRect,
            blockSize: blockPixels
        )
    }
}

struct CheckerboardPreview: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 8
            let columns = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            for row in 0..<rows {
                for column in 0..<columns {
                    let isLight = (row + column) % 2 == 0
                    let rect = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell,
                                      width: cell, height: cell)
                    context.fill(Path(rect), with: .color(isLight ? Color.white.opacity(0.72) : Color.black.opacity(0.65)))
                }
            }
        }
    }
}

// MARK: - Floating frosted-glass annotation toolbar

struct ToolbarPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct ToolbarConfirmButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 26)
            .background(
                Capsule()
                    .fill(Color(red: 0.0, green: 0.478, blue: 1.0)
                        .opacity(configuration.isPressed ? 0.72 : 1.0))
            )
            .scaleEffect(configuration.isPressed ? 0.93 : 1.0)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct ToolbarIconButton: View {
    let symbolName: String
    let help: String
    let isSelected: Bool
    var isDisabled: Bool = false
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(isDisabled ? 0.32 : (isSelected ? 1.0 : (isHovered ? 0.94 : 0.74))))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? Color.white.opacity(0.22)
                              : (isHovered && !isDisabled ? Color.white.opacity(0.10) : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(ToolbarPressStyle())
        .disabled(isDisabled)
        .onHover { isHovered = $0 }
        .help(help)
    }
}

struct AnnotationToolbar: View {
    @ObservedObject var overlay: SelectionOverlay

    var body: some View {
        HStack(spacing: 4) {
            ForEach(AnnotationTool.allCases) { tool in
                ToolbarIconButton(
                    symbolName: tool.symbolName,
                    help: tool.helpText,
                    isSelected: overlay.editor.selectedTool == tool
                ) {
                    overlay.toggleTool(tool)
                }
            }

            separator

            ForEach(AnnotationColor.allCases) { color in
                colorButton(color)
            }

            separator

            ForEach(AnnotationStrokeWidth.allCases) { width in
                widthButton(width)
            }

            separator

            ToolbarIconButton(
                symbolName: "arrow.uturn.backward",
                help: ShortcutTooltipFormatter.tooltip(title: "Undo", shortcut: "⌘Z"),
                isSelected: false,
                isDisabled: !overlay.editor.canUndo
            ) {
                overlay.undo()
            }
            ToolbarIconButton(
                symbolName: "trash",
                help: "Clear All",
                isSelected: false,
                isDisabled: !overlay.editor.canClear
            ) {
                overlay.clearAnnotations()
            }

            separator

            ToolbarIconButton(
                symbolName: "xmark",
                help: ShortcutTooltipFormatter.tooltip(title: "Cancel", shortcut: "Esc"),
                isSelected: false
            ) {
                overlay.onCancel?()
            }
            Button {
                overlay.confirmSelection()
            } label: {
                Image(systemName: "checkmark")
            }
            .buttonStyle(ToolbarConfirmButtonStyle())
            .help(ShortcutTooltipFormatter.tooltip(title: "Copy & Done", shortcut: "↩"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            ZStack {
                GlassView(material: .hudWindow, blendingMode: .withinWindow)
                    .allowsHitTesting(false)
                Color.black.opacity(0.30)
            }
        )
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: 7)
        .environment(\.colorScheme, .dark)
        .onHover { hovering in
            if hovering {
                NSCursor.arrow.set()
            } else {
                NSCursor.crosshair.set()
            }
        }
    }

    private var separator: some View {
        Rectangle()
            .fill(Color.white.opacity(0.18))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }

    private func colorButton(_ color: AnnotationColor) -> some View {
        let selected = overlay.editor.selectedColor == color
        return Button {
            overlay.selectColor(color)
        } label: {
            ZStack {
                Circle()
                    .fill(color.swiftUIColor)
                    .frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.4), radius: 1.5, x: 0, y: 1)
                Circle()
                    .strokeBorder(Color.white.opacity(selected ? 0.95 : 0), lineWidth: 1.8)
                    .frame(width: 21, height: 21)
                if selected {
                    Circle()
                        .fill(Color.white.opacity(0.14))
                        .frame(width: 24, height: 24)
                }
            }
            .frame(width: 24, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarPressStyle())
        .help(color.title)
    }

    private func widthButton(_ width: AnnotationStrokeWidth) -> some View {
        let selected = abs(overlay.editor.strokeWidth - width.rawValue) < 0.01
        return Button {
            overlay.setStrokeWidth(width.rawValue)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.22) : Color.clear)
                    .frame(width: 26, height: 28)
                Capsule()
                    .fill(Color.white.opacity(selected ? 1.0 : 0.6))
                    .frame(width: 15, height: max(2, width.rawValue))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(ToolbarPressStyle())
        .help(width.title)
    }
}

struct ViewfinderRect: View {
    let rect: CGRect
    private let cornerLength: CGFloat = 20
    private let cornerThickness: CGFloat = 3
    private let borderThickness: CGFloat = 1

    var body: some View {
        ZStack {
            // Main border
            Rectangle()
                .stroke(Color.white, lineWidth: borderThickness)
                .frame(width: rect.width, height: rect.height)
                .position(
                    x: rect.midX,
                    y: rect.midY
                )
                .shadow(color: .cyan, radius: 5)

            // Corner brackets
            Group {
                // Top-left
                CornerBracket(
                    position: CGPoint(x: rect.minX, y: rect.minY),
                    corner: .topLeft,
                    length: cornerLength,
                    thickness: cornerThickness
                )

                // Top-right
                CornerBracket(
                    position: CGPoint(x: rect.maxX, y: rect.minY),
                    corner: .topRight,
                    length: cornerLength,
                    thickness: cornerThickness
                )

                // Bottom-left
                CornerBracket(
                    position: CGPoint(x: rect.minX, y: rect.maxY),
                    corner: .bottomLeft,
                    length: cornerLength,
                    thickness: cornerThickness
                )

                // Bottom-right
                CornerBracket(
                    position: CGPoint(x: rect.maxX, y: rect.maxY),
                    corner: .bottomRight,
                    length: cornerLength,
                    thickness: cornerThickness
                )
            }
            .shadow(color: .cyan, radius: 5)

            // Dimension badge
            if rect.width > 0 && rect.height > 0 {
                DimensionBadge(width: Int(rect.width), height: Int(rect.height))
                    .position(
                        x: rect.midX,
                        y: rect.maxY - 30
                    )
            }
        }
    }
}

struct CornerBracket: View {
    let position: CGPoint
    let corner: CornerType
    let length: CGFloat
    let thickness: CGFloat

    enum CornerType {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    var body: some View {
        Path { path in
            switch corner {
            case .topLeft:
                // Horizontal line (left to right)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x + length, y: position.y))
                // Vertical line (top to bottom)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x, y: position.y + length))

            case .topRight:
                // Horizontal line (right to left)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x - length, y: position.y))
                // Vertical line (top to bottom)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x, y: position.y + length))

            case .bottomLeft:
                // Horizontal line (left to right)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x + length, y: position.y))
                // Vertical line (bottom to top)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x, y: position.y - length))

            case .bottomRight:
                // Horizontal line (right to left)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x - length, y: position.y))
                // Vertical line (bottom to top)
                path.move(to: CGPoint(x: position.x, y: position.y))
                path.addLine(to: CGPoint(x: position.x, y: position.y - length))
            }
        }
        .stroke(Color.white, lineWidth: thickness)
    }
}

struct DimensionBadge: View {
    let width: Int
    let height: Int
    @ObservedObject private var localizationManager = LocalizationManager.shared
    @ObservedObject private var shortcuts = ShortcutsManager.shared

    @available(macOS 12.3, *)
    var body: some View {
        let quality = shortcuts.captureQuality

        HStack(spacing: 8) {
            Text("\(width) × \(height)")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white)

            // Quality indicator
            HStack(spacing: 3) {
                Image(systemName: quality == .ultra4k ? "sparkles" : "rectangle.inset.filled")
                    .font(.system(size: 9, weight: .semibold))
                Text(quality.title)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
            }
            .foregroundColor(quality == .ultra4k ? .yellow : .cyan)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(quality == .ultra4k ? Color.yellow.opacity(0.2) : Color.cyan.opacity(0.2))
            )


            // Hint
            Text("enter_to_capture".localized)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.6))
                .padding(.leading, 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(GlassView(material: .hudWindow, blendingMode: .withinWindow))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(quality == .ultra4k ? Color.yellow.opacity(0.3) : Color.cyan.opacity(0.3), lineWidth: 1)
        )
    }
}

class SelectionWindow: NSPanel {
    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing backingStoreType: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        self.becomesKeyOnlyIfNeeded = false
    }

    override var canBecomeKey: Bool {
        return true
    }

    override var canBecomeMain: Bool { false }
}

struct MouseTrackingViewWrapper: NSViewRepresentable {
    var onMoved: (CGPoint) -> Void

    func makeNSView(context: Context) -> MouseTrackingNSView {
        let view = MouseTrackingNSView()
        view.onMoved = onMoved
        return view
    }

    func updateNSView(_ nsView: MouseTrackingNSView, context: Context) {
        nsView.onMoved = onMoved
    }
}

class MouseTrackingNSView: NSView {
    override var isFlipped: Bool { true }
    var onMoved: ((CGPoint) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for trackingArea in trackingAreas {
            removeTrackingArea(trackingArea)
        }

        // Track mouse moves even when not active application if possible, or at least when key
        let options: NSTrackingArea.Options = [.mouseMoved, .activeAlways, .inVisibleRect]
        addTrackingArea(NSTrackingArea(rect: bounds, options: options, owner: self, userInfo: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        onMoved?(point)
    }
}
