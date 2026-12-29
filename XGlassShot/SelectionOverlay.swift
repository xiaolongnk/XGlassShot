import SwiftUI
import Combine
import AppKit

@MainActor
class SelectionOverlay: ObservableObject {
    var onConfirm: (@MainActor (CGRect, [CaptureAnnotation], NSScreen, CGImage?) -> Void)?
    var onCancel: (@MainActor () -> Void)?

    @Published var selectionRect: CGRect = .zero
    @Published var isActive: Bool = false

    private var windows: [NSWindow] = []
    private var snapshots: [UInt32: CGImage] = [:]
    @Published private(set) var currentScreen: NSScreen?
    private var screenObserver: NSObjectProtocol?

    // Annotation editor state (annotations are relative to selectionRect top-left)
    @Published var editor = AnnotationEditorState()
    @Published var activeTextAnchor: CGPoint?
    @Published var textDraft: String = ""

    private var eventMonitor: Any?

    func show(screens: [NSScreen], snapshots: [UInt32: CGImage]) {
        guard !isActive else { return }
        self.snapshots = snapshots
        isActive = true
        editor.selectedTool = GlassCapPreferences.annotationTool()
        setupInputMonitoring()
        screenObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onCancel?() }
        }
        // Restrict explicit display choices, otherwise allow selection on any display.
        for screen in screens {
            let overlayWindow = SelectionWindow(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )

            overlayWindow.title = "Select on " + screen.localizedName
            overlayWindow.level = NSWindow.Level(Int(CGWindowLevelForKey(.maximumWindow)))
            overlayWindow.backgroundColor = .clear
            overlayWindow.isOpaque = false
            overlayWindow.ignoresMouseEvents = false
            overlayWindow.hidesOnDeactivate = false
            overlayWindow.acceptsMouseMovedEvents = true
            overlayWindow.collectionBehavior = [
                .canJoinAllSpaces,
                .fullScreenAuxiliary,
                .transient,
                .ignoresCycle
            ]

            let hostingView = NSHostingView(rootView: SelectionOverlayView(
                overlay: self, screen: screen, snapshot: snapshots[screen.displayIdentifier]
            ))
            hostingView.frame = NSRect(origin: .zero, size: screen.frame.size)
            overlayWindow.contentView = hostingView

            overlayWindow.orderFrontRegardless()
            windows.append(overlayWindow)
        }

        let index = screens.firstIndex { $0.frame.contains(NSEvent.mouseLocation) } ?? 0
        windows[index].makeKey()
    }

    func hide() {
        // Order out first so AppKit removes the window from the screen hierarchy,
        // then clear the content view to release the SwiftUI hosting tree.
        // Reversing this order (contentView = nil before orderOut) can leave the
        // window in an inconsistent state where orderOut has no visible effect,
        // causing the dim overlay to persist on screen.
        for window in windows {
            window.orderOut(nil)
            window.contentView = nil
        }
        windows.removeAll()
        snapshots.removeAll()
        onConfirm = nil
        onCancel = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        isActive = false
        selectionRect = .zero
        editor = AnnotationEditorState()
        activeTextAnchor = nil
        textDraft = ""
        currentScreen = nil

        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    private func setupInputMonitoring() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            return self?.handleKeyDown(event: event)
        }
    }

    private func handleKeyDown(event: NSEvent) -> NSEvent? {
        guard isActive else { return event }

        // Inline text editing consumes Esc/Return first; all other keys go to the field.
        if activeTextAnchor != nil {
            if event.keyCode == 53 { // Escape
                cancelTextInput()
                return nil
            } else if event.keyCode == 36 || event.keyCode == 76 { // Return / Numpad Enter
                commitTextInput()
                return nil
            }
            return event
        }

        if event.keyCode == 6 && event.modifierFlags.contains(.command) { // Cmd+Z
            undo()
            return nil
        }

        if event.keyCode == 36 || event.keyCode == 76 { // Enter/Return
            confirmSelection()
            return nil // Always consume Enter when overlay is active
        } else if event.keyCode == 53 { // Escape
            onCancel?()
            return nil // Consume event
        }

        let disallowedFlags: NSEvent.ModifierFlags = [.command, .control, .option]
        if event.modifierFlags.intersection(disallowedFlags).isEmpty,
           let characters = event.charactersIgnoringModifiers,
           let number = Int(characters),
           number >= 1, number <= AnnotationTool.allCases.count {
            toggleTool(AnnotationTool.allCases[number - 1])
            return nil
        }

        return event
    }

    func toggleTool(_ tool: AnnotationTool) {
        if activeTextAnchor != nil { commitTextInput() }
        var state = editor
        state.toggleTool(tool)
        editor = state
        if let selected = state.selectedTool {
            GlassCapPreferences.setAnnotationTool(selected)
        }
    }

    func selectColor(_ color: AnnotationColor) {
        var state = editor
        state.select(color: color)
        editor = state
    }

    func setStrokeWidth(_ width: CGFloat) {
        var state = editor
        state.setStrokeWidth(width)
        editor = state
    }

    func addAnnotation(_ annotation: CaptureAnnotation) {
        var state = editor
        state.add(annotation)
        editor = state
    }

    func undo() {
        var state = editor
        state.undo()
        editor = state
    }

    func clearAnnotations() {
        var state = editor
        state.clear()
        editor = state
    }

    func startNewSelection() {
        var state = editor
        state.clear()
        state.selectedTool = GlassCapPreferences.annotationTool()
        editor = state
        activeTextAnchor = nil
        textDraft = ""
    }

    func beginTextInput(at anchor: CGPoint) {
        activeTextAnchor = anchor
        textDraft = ""
        windows.first { $0.isKeyWindow }?.makeKey()
    }

    func commitTextInput() {
        guard let anchor = activeTextAnchor else { return }
        let trimmed = textDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        activeTextAnchor = nil
        textDraft = ""
        guard !trimmed.isEmpty else { return }
        addAnnotation(.text(origin: anchor, text: trimmed,
                            color: editor.selectedColor, fontSize: AnnotationDefaults.textFontSize))
    }

    func cancelTextInput() {
        activeTextAnchor = nil
        textDraft = ""
    }

    func confirmSelection() {
        guard isActive else { return }
        if activeTextAnchor != nil { commitTextInput() }
        guard let screen = currentScreen else {
            // No screen selected yet — hide the overlay so the user isn't stuck
            onCancel?()
            return
        }
        guard selectionRect.width > 10 && selectionRect.height > 10 else {
            // Selection too small — hide overlay so the user isn't stuck with
            // a persistent dim and a swallowed Enter key
            onCancel?()
            return
        }
        let rect = selectionRect
        let ann = editor.annotations
        let snapshot = snapshots[screen.displayIdentifier]
        let onConfirm = onConfirm
        hide()
        onConfirm?(rect, ann, screen, snapshot)
    }

    func isSelectedScreen(_ screen: NSScreen) -> Bool {
        guard let currentScreen else { return false }
        return currentScreen.displayIdentifier != 0 && currentScreen.displayIdentifier == screen.displayIdentifier
    }

    func setCurrentScreen(_ screen: NSScreen) {
        currentScreen = screen
    }
}

struct SelectionOverlayView: View {
    @ObservedObject var overlay: SelectionOverlay
    let screen: NSScreen
    let snapshot: CGImage?

    @State private var hoveredEdge: ResizeEdge = .none
    @State private var isResizing: Bool = false
    @State private var resizeEdge: ResizeEdge = .none
    @State private var initialRect: CGRect = .zero

    @State private var startPoint: CGPoint = .zero
    @State private var currentPoint: CGPoint = .zero
    @State private var isDragging: Bool = false
    @State private var isDrawingAnnotation: Bool = false
    @State private var activeDrawingTool: AnnotationTool?
    @State private var freehandPoints: [CGPoint] = []
    @State private var pendingTextPoint: CGPoint?
    @State private var toolbarSize: CGSize = AnnotationToolbarLayout.preferredSize
    @FocusState private var isTextFieldFocused: Bool

    private var isThisScreenActive: Bool {
        overlay.isSelectedScreen(screen)
    }

    private var hasValidSelection: Bool {
        overlay.selectionRect.width > 10 && overlay.selectionRect.height > 10
    }

    enum ResizeEdge {
        case none, top, bottom, left, right
    }

    var body: some View {
        GeometryReader { geometry in
            let screenSize = geometry.size
            ZStack(alignment: .topLeading) {
                drawingCanvas(screenSize: screenSize)

                if isThisScreenActive && hasValidSelection && !isDragging && !isResizing {
                    let toolbarFrame = AnnotationToolbarLayout.frame(
                        for: overlay.selectionRect,
                        screenBounds: CGRect(origin: .zero, size: screenSize),
                        toolbarSize: toolbarSize
                    )
                    AnnotationToolbar(overlay: overlay)
                        .fixedSize()
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(key: ToolbarSizePreferenceKey.self, value: proxy.size)
                            }
                        )
                        .onPreferenceChange(ToolbarSizePreferenceKey.self) { size in
                            if size.width > 0 && size.height > 0 { toolbarSize = size }
                        }
                        .position(x: toolbarFrame.midX, y: toolbarFrame.midY)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .center)))
                }

                if isThisScreenActive, let anchor = overlay.activeTextAnchor {
                    inlineTextField(anchor: anchor)
                }
            }
            .frame(width: screenSize.width, height: screenSize.height, alignment: .topLeading)
            .animation(.easeOut(duration: 0.18), value: hasValidSelection)
            .animation(.easeOut(duration: 0.18), value: isDragging)
            .animation(.easeOut(duration: 0.18), value: isResizing)
        }
    }

    @ViewBuilder
    private func drawingCanvas(screenSize: CGSize) -> some View {
        ZStack {
            if let snapshot {
                Image(decorative: snapshot, scale: 1)
                    .resizable()
                    .frame(width: screenSize.width, height: screenSize.height)
                    .allowsHitTesting(false)
            }
            // Dimmed background
            Color.black.opacity(0.3)
                .ignoresSafeArea()

            if isThisScreenActive && (isDragging || isResizing || overlay.selectionRect != .zero) {
                // Selection rectangle with viewfinder style
                ViewfinderRect(rect: overlay.selectionRect)

                // Committed annotations
                AnnotationPreviewLayer(
                    annotations: overlay.editor.annotations,
                    selectionRect: overlay.selectionRect,
                    snapshot: snapshot,
                    screenSize: screenSize
                )

                // Live drawing preview
                if let live = livePreviewAnnotation() {
                    AnnotationPreviewLayer(
                        annotations: [live],
                        selectionRect: overlay.selectionRect,
                        snapshot: snapshot,
                        screenSize: screenSize
                    )
                }
            }
        }
        .frame(width: screenSize.width, height: screenSize.height)
        .contentShape(Rectangle())
        .gesture(dragGesture(screenSize: screenSize))
        .background(
            MouseTrackingViewWrapper { location in
                guard isThisScreenActive && hasValidSelection else { return }

                // Check if hovering over edges
                hoveredEdge = detectEdge(at: location, rect: overlay.selectionRect)

                // Update cursor
                switch hoveredEdge {
                case .top, .bottom:
                    NSCursor.resizeUpDown.set()
                case .left, .right:
                    NSCursor.resizeLeftRight.set()
                case .none:
                    NSCursor.crosshair.set()
                }
            }
        )
    }

    private func inlineTextField(anchor: CGPoint) -> some View {
        TextField("Text", text: $overlay.textDraft)
            .textFieldStyle(.plain)
            .font(.system(size: AnnotationDefaults.textFontSize, weight: .semibold))
            .foregroundStyle(overlay.editor.selectedColor.swiftUIColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.62))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.4), lineWidth: 1)
            )
            .fixedSize()
            .focused($isTextFieldFocused)
            .onSubmit { overlay.commitTextInput() }
            .onAppear {
                DispatchQueue.main.async { isTextFieldFocused = true }
            }
            .offset(
                x: overlay.selectionRect.minX + anchor.x,
                y: overlay.selectionRect.minY + anchor.y
            )
    }

    private func dragGesture(screenSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isDragging && !isResizing && !isDrawingAnnotation && pendingTextPoint == nil {
                    if overlay.activeTextAnchor != nil {
                        overlay.commitTextInput()
                    }
                    let location = value.startLocation

                    // 1. Selection edges always win so border resizing stays
                    // reliable even while a default annotation tool is active.
                    let edge = isThisScreenActive ? detectEdge(at: location, rect: overlay.selectionRect) : .none
                    if edge != .none {
                        isResizing = true
                        resizeEdge = edge
                        initialRect = overlay.selectionRect
                        return
                    }

                    // 2. Inside a valid selection, the active tool draws.
                    // Text waits for a click to spawn the inline input.
                    if isThisScreenActive, hasValidSelection, overlay.selectionRect.contains(location) {
                        if let tool = overlay.editor.selectedTool {
                            if tool == .text {
                                pendingTextPoint = CGPoint(
                                    x: location.x - overlay.selectionRect.minX,
                                    y: location.y - overlay.selectionRect.minY
                                )
                                return
                            }
                            isDrawingAnnotation = true
                            activeDrawingTool = tool
                            let relative = relativePoint(location)
                            startPoint = relative
                            currentPoint = relative
                            freehandPoints = tool == .freehand ? [relative] : []
                            return
                        }
                        // 3. Inside without a tool does nothing.
                        return
                    }

                    // 4. Dragging outside starts a new selection (toolbar hides while dragging).
                    isDragging = true
                    overlay.setCurrentScreen(screen)
                    overlay.selectionRect = .zero
                    overlay.startNewSelection()
                    startPoint = location
                    currentPoint = location
                    updateSelectionRect(screenSize: screenSize)
                } else if isResizing {
                    updateResize(value: value, screenSize: screenSize)
                } else if isDrawingAnnotation {
                    let point = clampedRelativePoint(value.location)
                    currentPoint = point
                    if activeDrawingTool == .freehand {
                        if let last = freehandPoints.last {
                            let dx = point.x - last.x
                            let dy = point.y - last.y
                            if dx * dx + dy * dy >= 1 {
                                freehandPoints.append(point)
                            }
                        } else {
                            freehandPoints.append(point)
                        }
                    }
                } else if isDragging {
                    currentPoint = value.location
                    updateSelectionRect(screenSize: screenSize)
                }
            }
            .onEnded { _ in
                if let pending = pendingTextPoint {
                    pendingTextPoint = nil
                    overlay.beginTextInput(at: pending)
                    return
                }
                if isDrawingAnnotation {
                    finalizeAnnotation()
                    isDrawingAnnotation = false
                    activeDrawingTool = nil
                    freehandPoints.removeAll()
                    return
                }
                if isResizing {
                    isResizing = false
                    resizeEdge = .none
                    return
                }
                if isDragging {
                    isDragging = false
                }
            }
    }

    private func livePreviewAnnotation() -> CaptureAnnotation? {
        guard isDrawingAnnotation, let tool = activeDrawingTool else { return nil }
        let start = clamped(startPoint, in: overlay.selectionRect)
        let end = clamped(currentPoint, in: overlay.selectionRect)
        let color = overlay.editor.selectedColor
        let lineWidth = overlay.editor.strokeWidth

        switch tool {
        case .rectangle:
            return .rectangle(rect: annotationRect(start: start, end: end), color: color, lineWidth: lineWidth)
        case .ellipse:
            return .ellipse(rect: annotationRect(start: start, end: end), color: color, lineWidth: lineWidth)
        case .arrow:
            return .arrow(start: start, end: end, color: color, lineWidth: lineWidth)
        case .line:
            return .line(start: start, end: end, color: color, lineWidth: lineWidth)
        case .freehand:
            var points = freehandPoints
            if points.last != end { points.append(end) }
            return points.isEmpty ? nil : .freehand(points: points, color: color, lineWidth: lineWidth)
        case .mosaic:
            return .mosaic(rect: annotationRect(start: start, end: end), blockSize: AnnotationDefaults.mosaicBlockSize)
        case .text:
            return nil
        }
    }

    private func finalizeAnnotation() {
        guard let tool = activeDrawingTool else { return }
        let start = clamped(startPoint, in: overlay.selectionRect)
        let end = clamped(currentPoint, in: overlay.selectionRect)
        let color = overlay.editor.selectedColor
        let lineWidth = overlay.editor.strokeWidth

        switch tool {
        case .rectangle:
            let rect = annotationRect(start: start, end: end)
            if rect.width > 3 && rect.height > 3 {
                overlay.addAnnotation(.rectangle(rect: rect, color: color, lineWidth: lineWidth))
            }
        case .ellipse:
            let rect = annotationRect(start: start, end: end)
            if rect.width > 3 && rect.height > 3 {
                overlay.addAnnotation(.ellipse(rect: rect, color: color, lineWidth: lineWidth))
            }
        case .arrow:
            if hypot(end.x - start.x, end.y - start.y) > 4 {
                overlay.addAnnotation(.arrow(start: start, end: end, color: color, lineWidth: lineWidth))
            }
        case .line:
            if hypot(end.x - start.x, end.y - start.y) > 4 {
                overlay.addAnnotation(.line(start: start, end: end, color: color, lineWidth: lineWidth))
            }
        case .freehand:
            var points = freehandPoints
            if points.last != end { points.append(end) }
            if points.count > 1 {
                overlay.addAnnotation(.freehand(points: points, color: color, lineWidth: lineWidth))
            }
        case .mosaic:
            let rect = annotationRect(start: start, end: end)
            if rect.width > 4 && rect.height > 4 {
                overlay.addAnnotation(.mosaic(rect: rect, blockSize: AnnotationDefaults.mosaicBlockSize))
            }
        case .text:
            break
        }
    }

    private func relativePoint(_ location: CGPoint) -> CGPoint {
        CGPoint(
            x: location.x - overlay.selectionRect.minX,
            y: location.y - overlay.selectionRect.minY
        )
    }

    private func clampedRelativePoint(_ location: CGPoint) -> CGPoint {
        clamped(relativePoint(location), in: overlay.selectionRect)
    }

    private func clamped(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0), max(0, rect.width)),
            y: min(max(point.y, 0), max(0, rect.height))
        )
    }

    private func detectEdge(at point: CGPoint, rect: CGRect) -> ResizeEdge {
        guard rect.width > 10 && rect.height > 10 else { return .none }
        let threshold: CGFloat = 10

        let inHp = point.x >= rect.minX - threshold && point.x <= rect.maxX + threshold
        let inVp = point.y >= rect.minY - threshold && point.y <= rect.maxY + threshold

        if inHp && abs(point.y - rect.minY) <= threshold { return .top }
        if inHp && abs(point.y - rect.maxY) <= threshold { return .bottom }
        if inVp && abs(point.x - rect.minX) <= threshold { return .left }
        if inVp && abs(point.x - rect.maxX) <= threshold { return .right }

        return .none
    }

    private func updateResize(value: DragGesture.Value, screenSize: CGSize) {
        var newRect = initialRect
        let translation = value.translation

        switch resizeEdge {
        case .top:
            // Adjust minY, height changes inversely
            // Ensure height doesn't go negative
            let newHeight = max(10, initialRect.height - translation.height)
            let newY = initialRect.maxY - newHeight // Anchor bottom
            newRect.origin.y = newY
            newRect.size.height = newHeight

        case .bottom:
            // Adjust height
            newRect.size.height = max(10, initialRect.height + translation.height)

        case .left:
            // Adjust minX, width changes inversely
            let newWidth = max(10, initialRect.width - translation.width)
            let newX = initialRect.maxX - newWidth // Anchor right
            newRect.origin.x = newX
            newRect.size.width = newWidth

        case .right:
            // Adjust width
            newRect.size.width = max(10, initialRect.width + translation.width)

        case .none:
            break
        }

        overlay.selectionRect = newRect.intersection(CGRect(origin: .zero, size: screenSize))
    }

    private func updateSelectionRect(screenSize: CGSize) {
        overlay.selectionRect = CaptureGeometry.selection(start: startPoint, end: currentPoint,
            bounds: CGRect(origin: .zero, size: screenSize))
    }

    private func annotationRect(start: CGPoint, end: CGPoint) -> CGRect {
        let width = overlay.selectionRect.width
        let height = overlay.selectionRect.height

        let clampedMinX = max(0, min(start.x, end.x))
        let clampedMinY = max(0, min(start.y, end.y))
        let clampedMaxX = min(width, max(start.x, end.x))
        let clampedMaxY = min(height, max(start.y, end.y))

        return CGRect(
            x: clampedMinX,
            y: clampedMinY,
            width: max(0, clampedMaxX - clampedMinX),
            height: max(0, clampedMaxY - clampedMinY)
        )
    }
}

struct ToolbarSizePreferenceKey: PreferenceKey {
    static var defaultValue: CGSize = AnnotationToolbarLayout.preferredSize
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0 && next.height > 0 { value = next }
    }
}
