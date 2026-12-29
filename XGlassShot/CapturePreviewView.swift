import SwiftUI
import AppKit
import AVKit
import AVFoundation

@available(macOS 12.3, *)
struct CapturePreviewView: View {
    @ObservedObject var storageManager: StorageManager
    @ObservedObject var toast: ToastPresenter
    @Binding var showSidebar: Bool
    @Binding var showTextRail: Bool

    @AppStorage(GlassCapPreferences.clickHistoryToCopyKey) private var clickHistoryToCopy = true

    @ObservedObject private var overlayManager = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var historyManager = ClipboardRegisterManager.shared
    @ObservedObject private var shortcuts = ShortcutsManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var clipboardStore = ClipboardHistoryStore.shared

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    // Action states
    @State private var isExtracting = false
    @State private var extractedText: String?
    private struct ExportRequest: Identifiable {
        let id = UUID()
        let url: URL
    }
    @State private var beautifulExport: ExportRequest?
    @State private var gifExport: ExportRequest?
    @State private var showOCRPopover = false
    @State private var isBeautified = false
    @State private var isTrashing = false

    // Post-capture collapsible annotation state
    @State private var postAnnotation = PostCaptureAnnotationPreferences.restoredState()
    @State private var focusSidebars = AnnotationFocusSidebarState()
    @State private var activeDragStart: CGPoint?
    @State private var activeDragCurrent: CGPoint?
    @State private var activeFreehand: [CGPoint] = []
    @State private var pendingTextOrigin: CGPoint?
    @State private var pendingTextDraft = ""
    @FocusState private var isTextInputFocused: Bool
    @State private var annotationKeyMonitor: Any?

    private var displayedURL: URL? { historyManager.previewURL ?? storageManager.lastCaptureURL }
    private var previewThumbnail: NSImage? {
        historyManager.previewURL == nil ? storageManager.lastCaptureThumbnail : historyManager.previewThumbnail
    }
    private var isLoadingPreview: Bool {
        historyManager.previewURL == nil ? storageManager.isLoadingThumbnail : historyManager.isLoadingPreview
    }
    private var isImage: Bool {
        guard let url = displayedURL else { return false }
        return CaptureHistory.isImage(url)
    }
    private var isVideo: Bool {
        guard let url = displayedURL else { return false }
        return CaptureHistory.isVideo(url)
    }
    private var isGIF: Bool {
        guard let url = displayedURL else { return false }
        return CaptureHistory.isGIF(url)
    }
    private var historyEntries: [CaptureHistoryEntry] { historyManager.history.entries }

    var body: some View {
        let palette = StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
        HStack(spacing: 0) {
            // Collapsible Left History Sidebar (zero overlap with canvas)
            if showSidebar {
                historySidebar(palette: palette)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            // Main Stage Canvas (85%+ clean space)
            GeometryReader { geometry in
                let compact = geometry.size.width <= 680
                let size = geometry.size
                let fillOpacity = reduceTransparency
                    ? 1.0
                    : GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: appearance.transparency)
                ZStack {
                    OntideStageSurface(theme: appearance.theme, isDark: palette.isDark)
                        .opacity(fillOpacity)

                    previewContent(palette: palette, size: size, compact: compact)

                    if overlayManager.isRecording {
                        RecordingBarView(palette: palette)
                            .padding(.top, 14)
                            .frame(width: size.width, height: size.height, alignment: .top)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .zIndex(6)
                    }

                    if postAnnotation.isOpen && isImage && !isGIF && previewThumbnail != nil {
                        floatingAnnotationToolbar(palette: palette, compact: compact)
                            .padding(.top, 14)
                            .frame(width: size.width, height: size.height, alignment: .top)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .zIndex(5)
                    }

                    floatingActionPill(palette: palette, compact: compact)
                        .padding(.bottom, 22)
                        .frame(width: size.width, height: size.height, alignment: .bottom)
                }
                .frame(width: size.width, height: size.height)
            }

            // Symmetric Collapsible Right Text Clipboard Rail (zero overlap with canvas)
            if showTextRail {
                TextClipboardRailView(
                    store: clipboardStore,
                    toast: toast,
                    palette: palette
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .sheet(item: $beautifulExport) { request in
            if let image = NSImage(contentsOf: request.url) {
                BeautifulExportView(sourceImage: image)
            } else {
                VStack(spacing: 16) {
                    Text("Preview unavailable".localized)
                    Button("Done".localized) { beautifulExport = nil }
                }.padding(24)
            }
        }
        .sheet(item: $gifExport) { request in
            GIFExportView(sourceURL: request.url) { exportedURL in
                toast.show("GIF Exported".localized + " · " + exportedURL.lastPathComponent)
            }
        }
        .onChange(of: overlayManager.pendingPostAction) { _, _ in consumePostAction() }
        .onChange(of: displayedURL) { _, _ in
            showOCRPopover = false
            extractedText = nil
            resetPostAnnotationSession()
        }
        .onChange(of: postAnnotation.isOpen) { _, open in
            if open {
                installAnnotationKeyMonitor()
                withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                    var historyOpen = showSidebar
                    var clipboardOpen = showTextRail
                    focusSidebars.enter(historyOpen: &historyOpen, clipboardOpen: &clipboardOpen)
                    showSidebar = historyOpen
                    showTextRail = clipboardOpen
                }
            } else {
                removeAnnotationKeyMonitor()
                withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                    var historyOpen = showSidebar
                    var clipboardOpen = showTextRail
                    focusSidebars.exit(historyOpen: &historyOpen, clipboardOpen: &clipboardOpen)
                    showSidebar = historyOpen
                    showTextRail = clipboardOpen
                }
            }
        }
        .onAppear {
            consumePostAction()
            if ProcessInfo.processInfo.environment["GLASSCAP_AUDIT_ANNOTATE"] == "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                    seedAuditAnnotationShowcase()
                }
            }
        }
        .onDisappear { removeAnnotationKeyMonitor() }
    }

    // MARK: - Collapsible Left History Sidebar

    private func historySidebar(palette: StudioPalette) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("History".localized)
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(palette.textTertiary)
                Spacer()
                Text("\(historyEntries.count)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if historyEntries.isEmpty {
                Spacer()
                Text("Ready to capture".localized)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(historyEntries) { entry in
                            SidebarHistoryCard(
                                entry: entry,
                                image: historyManager.historyThumbnail(for: entry.url),
                                isActive: displayedURL.map { CaptureHistory.normalizedURL($0) == entry.url } ?? false,
                                palette: palette,
                                onTap: {
                                    let copied = historyManager.selectHistoryItem(
                                        entry.url,
                                        copyImmediately: clickHistoryToCopy
                                    )
                                    if copied {
                                        toast.show("Copied".localized, duration: 0.8)
                                    }
                                }
                            )
                            .task(id: entry.url) {
                                historyManager.requestHistoryThumbnail(for: entry.url)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .padding(.bottom, 12)
                }
            }
        }
        .frame(width: 178)
        .background { sidebarGlassBackground(palette: palette) }
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Color.white.opacity(palette.isDark ? 0.20 : 0.55), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 0.75)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(reduceTransparency ? palette.hairline : palette.glassDivider)
                .frame(width: 0.5)
        }
    }

    @ViewBuilder
    private func sidebarGlassBackground(palette: StudioPalette) -> some View {
        if reduceTransparency {
            palette.windowBackground
        } else {
            ZStack {
                GlassView(material: .sidebar, blendingMode: .behindWindow)
                palette.sidebarGlassVeil
                    .opacity(max(0.35, 1.0 - appearance.transparency * 0.7))
            }
        }
    }

    // MARK: - Clean Stage Canvas

    @ViewBuilder
    private func previewContent(palette: StudioPalette, size: CGSize, compact: Bool) -> some View {
        let horizontal: CGFloat = compact ? 20 : 44
        let top: CGFloat = (postAnnotation.isOpen || overlayManager.isRecording) ? 68 : (compact ? 20 : 34)
        let bottom: CGFloat = 88
        let contentHeight = max(0, size.height - top - bottom)
        let contentWidth = max(0, size.width - horizontal * 2)

        ZStack {
            if isVideo, let url = displayedURL {
                videoPreview(url: url, palette: palette, maxHeight: contentHeight)
                    .accessibilityLabel("Capture preview".localized)
            } else if isGIF, let url = displayedURL {
                gifPreview(url: url, palette: palette)
                    .accessibilityLabel("Capture preview".localized)
            } else if let image = previewThumbnail {
                previewImage(image, palette: palette)
                    .onDrag {
                        guard !postAnnotation.isOpen, let url = displayedURL else { return NSItemProvider() }
                        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
                    }
                    .accessibilityLabel("Capture preview".localized)
            } else if isLoadingPreview {
                ProgressView().controlSize(.small)
            } else {
                emptyState(palette: palette)
            }
        }
        .frame(maxWidth: contentWidth, maxHeight: contentHeight)
        .frame(width: size.width, height: size.height)
        .offset(y: (top - bottom) / 2)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: postAnnotation.isOpen)
    }

    private func videoPreview(url: URL, palette: StudioPalette, maxHeight: CGFloat) -> some View {
        VideoPreviewCard(url: url, palette: palette, toast: toast, maxHeight: maxHeight)
    }

    private func gifPreview(url: URL, palette: StudioPalette) -> some View {
        ZStack(alignment: .topTrailing) {
            AnimatedGIFView(url: url)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 1)
                )
                .shadow(color: palette.previewShadow, radius: 24, y: 12)
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }

            HStack(spacing: 5) {
                Circle()
                    .fill(palette.coral)
                    .frame(width: 6, height: 6)
                Text("GIF")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.coral)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                Capsule().fill(palette.coral.opacity(0.14))
            )
            .padding(10)
        }
    }

    @ViewBuilder
    private func previewImage(_ image: NSImage, palette: StudioPalette) -> some View {
        let rawImageView = Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .overlay {
                if postAnnotation.isOpen || postAnnotation.hasAnnotations {
                    postCaptureAnnotationOverlay(image: image, palette: palette)
                }
            }

        if isBeautified && !postAnnotation.isOpen {
            rawImageView
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: palette.previewShadow, radius: 20, y: 10)
                .padding(30)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(palette.beautifyGradient)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(palette.isDark ? 0.14 : 0.55), lineWidth: 1)
                )
                .shadow(color: palette.previewShadow, radius: 24, y: 14)
        } else {
            rawImageView
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(postAnnotation.isOpen ? palette.accent.opacity(0.65) : palette.hairline,
                                      lineWidth: postAnnotation.isOpen ? 1.5 : 1)
                )
                .shadow(color: palette.previewShadow, radius: 24, y: 12)
        }
    }

    // MARK: - Collapsible Post-Capture Annotation Toolbar & Canvas

    private func floatingAnnotationToolbar(palette: StudioPalette, compact: Bool) -> some View {
        HStack(spacing: 4) {
            // Shape & Drawing Tools
            HStack(spacing: 2) {
                ForEach(PostCaptureAnnotationState.supportedTools) { tool in
                    let selected = postAnnotation.selectedTool == tool
                    Button {
                        postAnnotation.select(tool: tool)
                        PostCaptureAnnotationPreferences.save(tool: tool)
                    } label: {
                        Image(systemName: tool.symbolName)
                            .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? palette.accent : palette.textPrimary)
                            .frame(width: 28, height: 28)
                            .background(
                                Capsule().fill(selected ? palette.accentSoft : Color.clear)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help(tool.title)
                    .accessibilityLabel(tool.title)
                }
            }

            toolbarDivider(palette: palette)

            // 6 Crisp Color Picker Dots
            HStack(spacing: 5) {
                ForEach(AnnotationColor.allCases) { color in
                    let isSelected = postAnnotation.selectedColor == color
                    Button {
                        postAnnotation.select(color: color)
                        PostCaptureAnnotationPreferences.save(color: color)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 15, height: 15)
                                .overlay(
                                    Circle().strokeBorder(
                                        color == .white ? Color.black.opacity(0.28) : Color.white.opacity(0.45),
                                        lineWidth: 0.75
                                    )
                                )
                            if isSelected {
                                Circle()
                                    .strokeBorder(palette.accent, lineWidth: 1.75)
                                    .frame(width: 21, height: 21)
                            }
                        }
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help(color.title)
                    .accessibilityLabel(color.title)
                }
            }

            toolbarDivider(palette: palette)

            // 3-Dot Stroke Width Selector (S / M / L)
            HStack(spacing: 3) {
                ForEach(AnnotationStrokeWidth.allCases) { width in
                    let selected = abs(postAnnotation.strokeWidth - width.rawValue) < 0.01
                    let dotSize: CGFloat = width == .thin ? 4.5 : (width == .medium ? 7 : 9.5)
                    Button {
                        postAnnotation.setStrokeWidth(width.rawValue)
                        PostCaptureAnnotationPreferences.save(strokeWidth: width.rawValue)
                    } label: {
                        Circle()
                            .fill(selected ? palette.accent : palette.textSecondary.opacity(0.65))
                            .frame(width: dotSize, height: dotSize)
                            .frame(width: 22, height: 26)
                            .background(
                                Capsule().fill(selected ? palette.accentSoft : Color.clear)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help(width.title)
                    .accessibilityLabel(width.title)
                }
            }

            toolbarDivider(palette: palette)

            // Undo, Clear, Save / Done
            Button {
                _ = postAnnotation.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(postAnnotation.canUndo ? palette.textPrimary : palette.textTertiary)
                    .frame(width: 26, height: 28)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .disabled(!postAnnotation.canUndo)
            .help("Undo".localized + " (⌘Z)")
            .accessibilityLabel("Undo".localized)

            Button {
                postAnnotation.clear()
                pendingTextOrigin = nil
                pendingTextDraft = ""
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(postAnnotation.canClear ? palette.coral : palette.textTertiary)
                    .frame(width: 26, height: 28)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .disabled(!postAnnotation.canClear)
            .help("Clear".localized)
            .accessibilityLabel("Clear".localized)

            Button {
                saveAndCloseAnnotations()
            } label: {
                Text(postAnnotation.hasAnnotations ? "Save".localized : "Done".localized)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(Capsule().fill(palette.accent))
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help(postAnnotation.hasAnnotations ? "Save".localized : "Done".localized)
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background { floatingPillBackground(palette: palette) }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func toolbarDivider(palette: StudioPalette) -> some View {
        Rectangle()
            .fill(palette.hairline)
            .frame(width: 1, height: 18)
            .padding(.horizontal, 3)
    }

    private func postCaptureAnnotationOverlay(image: NSImage, palette: StudioPalette) -> some View {
        GeometryReader { geo in
            let imageRect = CGRect(origin: .zero, size: geo.size)
            let renderList = currentPostCaptureRenderAnnotations(in: geo.size)

            ZStack(alignment: .topLeading) {
                AnnotationVectorCanvas(annotations: renderList, selectionRect: imageRect)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)

                ForEach(Array(renderList.enumerated()), id: \.offset) { _, ann in
                    if case .text(let origin, let text, let color, let fontSize) = ann {
                        AnnotationTextBadge(text: text, color: color, fontSize: fontSize)
                            .offset(x: origin.x, y: origin.y)
                            .allowsHitTesting(false)
                    }
                }

                if let origin = pendingTextOrigin {
                    let pos = CGPoint(x: origin.x * geo.size.width, y: origin.y * geo.size.height)
                    TextField("Text", text: $pendingTextDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: AnnotationDefaults.textFontSize, weight: .semibold))
                        .foregroundStyle(postAnnotation.selectedColor.swiftUIColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(width: 160)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(0.68))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.accent, lineWidth: 1.5)
                        )
                        .focused($isTextInputFocused)
                        .onSubmit { commitPendingText() }
                        .offset(
                            x: min(max(pos.x, 4), max(4, geo.size.width - 168)),
                            y: min(max(pos.y, 4), max(4, geo.size.height - 34))
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard postAnnotation.isOpen else { return }
                        if postAnnotation.selectedTool == .text { return }
                        let start = PostCaptureAnnotationState.normalizedPoint(value.startLocation, in: imageRect)
                        let current = PostCaptureAnnotationState.normalizedPoint(value.location, in: imageRect)
                        if activeDragStart == nil {
                            activeDragStart = start
                            if postAnnotation.selectedTool == .freehand {
                                activeFreehand = [start]
                            }
                        }
                        activeDragCurrent = current
                        if postAnnotation.selectedTool == .freehand {
                            if let last = activeFreehand.last {
                                if hypot(current.x - last.x, current.y - last.y) > 0.002 {
                                    activeFreehand.append(current)
                                }
                            } else {
                                activeFreehand = [current]
                            }
                        }
                    }
                    .onEnded { value in
                        guard postAnnotation.isOpen else { return }
                        let start = PostCaptureAnnotationState.normalizedPoint(value.startLocation, in: imageRect)
                        let end = PostCaptureAnnotationState.normalizedPoint(value.location, in: imageRect)
                        if postAnnotation.selectedTool == .text {
                            if pendingTextOrigin != nil { commitPendingText() }
                            pendingTextOrigin = end
                            pendingTextDraft = ""
                            DispatchQueue.main.async { isTextInputFocused = true }
                            return
                        }
                        commitDragAnnotation(start: start, end: end)
                    }
            )
            .allowsHitTesting(postAnnotation.isOpen)
        }
    }

    private func currentPostCaptureRenderAnnotations(in size: CGSize) -> [CaptureAnnotation] {
        var normalized = postAnnotation.annotations
        if let start = activeDragStart, let current = activeDragCurrent {
            if let live = makeNormalizedAnnotation(start: start, end: current, freehand: activeFreehand) {
                normalized.append(live)
            }
        }
        return PostCaptureAnnotationState.denormalized(normalized, for: size, lineWidthScale: 1.0)
    }

    private func makeNormalizedAnnotation(start: CGPoint, end: CGPoint, freehand: [CGPoint]) -> CaptureAnnotation? {
        let color = postAnnotation.selectedColor
        let lw = postAnnotation.strokeWidth
        switch postAnnotation.selectedTool {
        case .rectangle:
            let rect = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y).standardized
            return (rect.width > 0.004 || rect.height > 0.004) ? .rectangle(rect: rect, color: color, lineWidth: lw) : nil
        case .ellipse:
            let rect = CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y).standardized
            return (rect.width > 0.004 || rect.height > 0.004) ? .ellipse(rect: rect, color: color, lineWidth: lw) : nil
        case .arrow:
            return hypot(end.x - start.x, end.y - start.y) > 0.006 ? .arrow(start: start, end: end, color: color, lineWidth: lw) : nil
        case .line:
            return hypot(end.x - start.x, end.y - start.y) > 0.006 ? .line(start: start, end: end, color: color, lineWidth: lw) : nil
        case .freehand:
            var pts = freehand
            if pts.last != end { pts.append(end) }
            return pts.count > 1 ? .freehand(points: pts, color: color, lineWidth: lw) : nil
        case .text, .mosaic:
            return nil
        }
    }

    private func commitDragAnnotation(start: CGPoint, end: CGPoint) {
        if let created = makeNormalizedAnnotation(start: start, end: end, freehand: activeFreehand) {
            postAnnotation.add(created)
        }
        activeDragStart = nil
        activeDragCurrent = nil
        activeFreehand = []
    }

    private func commitPendingText() {
        let trimmed = pendingTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if let origin = pendingTextOrigin, !trimmed.isEmpty {
            postAnnotation.add(.text(origin: origin, text: trimmed, color: postAnnotation.selectedColor,
                                     fontSize: AnnotationDefaults.textFontSize))
        }
        pendingTextOrigin = nil
        pendingTextDraft = ""
        isTextInputFocused = false
    }

    private func resetPostAnnotationSession() {
        postAnnotation.close()
        postAnnotation.clear()
        activeDragStart = nil
        activeDragCurrent = nil
        activeFreehand = []
        pendingTextOrigin = nil
        pendingTextDraft = ""
    }

    private func toggleAnnotateToolbar() {
        if postAnnotation.isOpen {
            saveAndCloseAnnotations()
        } else {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                postAnnotation.toggleOpen()
            }
        }
    }

    private func saveAndCloseAnnotations() {
        if pendingTextOrigin != nil { commitPendingText() }
        if postAnnotation.hasAnnotations, let url = displayedURL {
            bakeAnnotations(to: url, copyAfter: false)
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
            postAnnotation.close()
        }
    }

    @discardableResult
    private func bakeAnnotations(to url: URL, copyAfter: Bool) -> Bool {
        guard postAnnotation.hasAnnotations else { return false }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let nsImage = NSImage(contentsOf: url),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            toast.show("Preview unavailable".localized, style: .error)
            return false
        }
        let baked = CaptureAnnotationRenderer.renderNormalized(
            annotations: postAnnotation.annotations,
            onto: cgImage
        )
        do {
            try CaptureAnnotationRenderer.writeAnnotatedImage(baked, to: url)
            postAnnotation.clear()
            historyManager.reloadImageCaches(for: url)
            storageManager.reloadLastCaptureThumbnail(matching: url)
            if copyAfter {
                let annotated = NSImage(cgImage: baked, size: NSSize(width: baked.width, height: baked.height))
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([annotated])
                toast.show("Image copied".localized + " (⌘C)")
            } else {
                toast.show("Annotations saved".localized)
            }
            return true
        } catch {
            NSSound.beep()
            toast.show("Preview unavailable".localized, style: .error)
            return false
        }
    }

    private func installAnnotationKeyMonitor() {
        removeAnnotationKeyMonitor()
        annotationKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard postAnnotation.isOpen else { return event }
            if event.keyCode == 53 { // Esc
                if pendingTextOrigin != nil {
                    pendingTextOrigin = nil
                    pendingTextDraft = ""
                    return nil
                }
                withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
                    postAnnotation.close()
                }
                return nil
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if flags == .command && event.charactersIgnoringModifiers?.lowercased() == "z" {
                if postAnnotation.canUndo {
                    _ = postAnnotation.undo()
                    return nil
                }
            }
            return event
        }
    }

    private func removeAnnotationKeyMonitor() {
        if let monitor = annotationKeyMonitor {
            NSEvent.removeMonitor(monitor)
            annotationKeyMonitor = nil
        }
    }

    private func seedAuditAnnotationShowcase() {
        guard isImage, !isGIF, previewThumbnail != nil else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
            postAnnotation.isOpen = true
            postAnnotation.selectedTool = .arrow
            postAnnotation.selectedColor = .red
            postAnnotation.annotations = [
                .rectangle(rect: CGRect(x: 0.14, y: 0.18, width: 0.28, height: 0.22), color: .red, lineWidth: 4),
                .ellipse(rect: CGRect(x: 0.56, y: 0.22, width: 0.24, height: 0.20), color: .blue, lineWidth: 4),
                .arrow(start: CGPoint(x: 0.44, y: 0.62), end: CGPoint(x: 0.58, y: 0.41), color: .amber, lineWidth: 4),
                .line(start: CGPoint(x: 0.16, y: 0.72), end: CGPoint(x: 0.46, y: 0.72), color: .green, lineWidth: 4),
                .freehand(points: [
                    CGPoint(x: 0.56, y: 0.68),
                    CGPoint(x: 0.62, y: 0.62),
                    CGPoint(x: 0.68, y: 0.71),
                    CGPoint(x: 0.75, y: 0.60),
                    CGPoint(x: 0.82, y: 0.68)
                ], color: .white, lineWidth: 4)
            ]
        }
    }

    private func emptyState(palette: StudioPalette) -> some View {
        VStack(spacing: 12) {
            Image(systemName: displayedURL == nil ? "viewfinder" : "photo")
                .font(.system(size: 38, weight: .ultraLight))
                .foregroundStyle(palette.textTertiary)
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(displayedURL == nil ? "Your next great capture".localized : "Preview unavailable".localized)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("Choose an area on any display".localized)
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.textSecondary)
            }

            Text("⌘ ⇧ 2")
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(palette.segmentBackground)
                        .overlay(Capsule().strokeBorder(palette.hairline, lineWidth: 0.5))
                )
                .padding(.top, 2)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.surface.opacity(0.75))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 1)
                )
                .shadow(color: palette.previewShadow.opacity(0.4), radius: 16, y: 8)
        )
    }

    // MARK: - Single Compact Floating Action Pill

    private func floatingActionPill(palette: StudioPalette, compact: Bool) -> some View {
        let url = displayedURL
        let isVideoFile = url.map(CaptureHistory.isVideo) ?? false
        let copyTitle = isGIF ? "Copy GIF".localized : "Copy".localized
        let copyHelp = isGIF
            ? "Copy GIF".localized
            : (isVideoFile ? "Copy".localized : "Copy image".localized)

        return HStack(spacing: 2) {
            PillActionButton(
                title: copyTitle,
                systemImage: "doc.on.doc",
                palette: palette,
                help: copyHelp
            ) {
                guard let url else { return }
                if isVideoFile {
                    if historyManager.copyVideoFile(at: url) {
                        toast.show("Copied".localized + " (⌘C)")
                    }
                } else if isImage {
                    copyImage(at: url)
                } else {
                    NSWorkspace.shared.open(url)
                }
            }
            .disabled(url == nil || (isImage && !isGIF && previewThumbnail == nil))

            if isVideoFile, let url {
                PillActionButton(
                    title: "Export GIF".localized,
                    systemImage: "square.and.arrow.down",
                    isActive: gifExport != nil,
                    palette: palette,
                    help: "Export GIF".localized
                ) {
                    gifExport = ExportRequest(url: url)
                }
            }

            if isImage && !isGIF, let url {
                PillActionButton(
                    title: compact ? nil : "Annotate".localized,
                    systemImage: "pencil.tip.crop.circle",
                    isActive: postAnnotation.isOpen,
                    palette: palette,
                    help: "Annotate".localized
                ) {
                    toggleAnnotateToolbar()
                }
                .disabled(previewThumbnail == nil)

                PillActionButton(
                    title: compact ? nil : "Beautify".localized,
                    systemImage: "sparkles.rectangle.stack",
                    isActive: isBeautified,
                    palette: palette,
                    help: "Beautify".localized
                ) {
                    isBeautified.toggle()
                    beautifulExport = ExportRequest(url: url)
                }
            }

            if !isVideoFile {
                PillActionButton(
                    title: compact ? nil : "OCR".localized,
                    systemImage: "text.viewfinder",
                    isActive: showOCRPopover,
                    palette: palette,
                    help: "OCR".localized
                ) {
                    runOCR()
                }
                .disabled(url == nil || isExtracting)
                .popover(isPresented: $showOCRPopover, arrowEdge: .bottom) {
                    ocrPopoverContent(palette: palette)
                }
            }

            PillActionButton(
                title: compact ? nil : "Path".localized,
                systemImage: "link",
                palette: palette,
                help: "Copy Path".localized
            ) {
                guard let url else { return }
                copyPath(at: url)
            }
            .disabled(url == nil)

            Rectangle()
                .fill(palette.hairline)
                .frame(width: 1, height: 18)
                .padding(.horizontal, 4)

            PillActionButton(
                title: compact ? nil : "Reveal".localized,
                systemImage: "folder",
                palette: palette,
                help: "reveal_file".localized
            ) {
                guard let url else { return }
                NSWorkspace.shared.activateFileViewerSelecting([url])
                toast.show("Revealed in Finder".localized)
            }
            .disabled(url == nil)

            PillActionButton(
                title: compact ? nil : "Delete".localized,
                systemImage: "trash",
                isDanger: true,
                palette: palette,
                help: "Move to Trash".localized
            ) {
                guard let url else { return }
                moveToTrash(url)
            }
            .disabled(url == nil || isTrashing)
        }
        .padding(.horizontal, 7)
        .frame(height: 44)
        .background { floatingPillBackground(palette: palette) }
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func floatingPillBackground(palette: StudioPalette) -> some View {
        let shape = Capsule()
        if reduceTransparency {
            shape
                .fill(palette.windowBackground)
                .overlay(shape.strokeBorder(palette.hairline, lineWidth: 0.5))
                .shadow(color: palette.pillShadow, radius: 18, y: 8)
        } else {
            Group {
                if #available(macOS 26.0, *) {
                    Color.clear.glassEffect(.regular, in: Capsule())
                } else {
                    shape.fill(.ultraThinMaterial)
                }
            }
            .overlay(
                shape.strokeBorder(palette.glassTopSpecularGradient, lineWidth: 0.75)
            )
            .shadow(color: palette.pillShadow, radius: 18, y: 8)
            .shadow(color: Color.black.opacity(palette.isDark ? 0.25 : 0.05), radius: 2, y: 1)
        }
    }

    // MARK: - Actions

    private func copyImage(at url: URL) {
        if postAnnotation.hasAnnotations {
            _ = bakeAnnotations(to: url, copyAfter: true)
            return
        }
        guard historyManager.copyImage(at: url) else { return }
        toast.show((CaptureHistory.isGIF(url) ? "GIF copied".localized : "Image copied".localized) + " (⌘C)")
    }

    private func copyPath(at url: URL) {
        guard CapturePathClipboard.copyPath(of: url) else { return }
        toast.show("Path copied".localized + ": " + CapturePathClipboard.abbreviatedPath(of: url))
    }

    private func moveToTrash(_ url: URL) {
        guard !isTrashing else { return }
        let normalized = CaptureHistory.normalizedURL(url)
        let isLatest = storageManager.lastCaptureURL.map { CaptureHistory.normalizedURL($0) == normalized } ?? false
        let wasPreview = historyManager.previewURL.map { CaptureHistory.normalizedURL($0) == normalized } ?? false
        let wasDisplayed = isLatest || wasPreview
            || (displayedURL.map { CaptureHistory.normalizedURL($0) == normalized } ?? false)
        isTrashing = true
        defer { isTrashing = false }
        do {
            try historyManager.trash(url: url)
            if isLatest {
                storageManager.forgetLastCapture(matching: url)
                historyManager.showLatest(url: nil)
            }
            if wasDisplayed, isLatest, !historyManager.history.entries.isEmpty {
                historyManager.browse(.older, from: nil)
            } else if wasDisplayed, historyManager.previewURL == nil,
                      storageManager.lastCaptureURL == nil, !historyManager.history.entries.isEmpty {
                historyManager.browse(.older, from: nil)
            }
            if wasDisplayed, isBeautified { isBeautified = false }
            showOCRPopover = false
            extractedText = nil
            toast.show("Moved capture to Trash".localized)
        } catch {
            NSSound.beep()
            toast.show("Could not move capture to Trash".localized, style: .error)
        }
    }

    private func consumePostAction() {
        guard let request = overlayManager.pendingPostAction else { return }
        overlayManager.pendingPostAction = nil
        switch request.action {
        case .copyText: runOCR(url: request.url)
        case .beautify:
            isBeautified = true
            beautifulExport = ExportRequest(url: request.url)
        case .none: break
        }
    }

    // MARK: - OCR Popover

    @ViewBuilder
    private func ocrPopoverContent(palette: StudioPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Extracted Text".localized)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                if let text = extractedText, !text.isEmpty {
                    Button("Copy".localized) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        showOCRPopover = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.accent)
                }
            }
            if let text = extractedText {
                if text.isEmpty {
                    Text("No text found in this image.".localized)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                } else {
                    ScrollView {
                        Text(text)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private func runOCR(url sourceURL: URL? = nil) {
        guard let url = sourceURL ?? displayedURL else { return }
        isExtracting = true
        extractedText = nil
        showOCRPopover = false
        Task {
            do {
                let text = try await OCRManager.shared.extractText(from: url)
                guard displayedURL == url else { isExtracting = false; return }
                extractedText = text
                if !text.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    ClipboardRegisterManager.shared.setOCRText(text, forURL: url)
                    toast.show("OCR text extracted & copied".localized)
                }
            } catch {
                guard displayedURL == url else { isExtracting = false; return }
                extractedText = error.localizedDescription
            }
            isExtracting = false
            showOCRPopover = true
        }
    }
}

// MARK: - Subviews

private struct PillActionButton: View {
    let title: String?
    let systemImage: String
    var isActive = false
    var isDanger = false
    let palette: StudioPalette
    let help: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let fg: Color = {
            if isActive { return palette.accent }
            if isDanger && isHovered { return palette.coral }
            return palette.textPrimary
        }()

        let bg: Color = {
            if isActive { return palette.accentSoft }
            if isDanger && isHovered { return palette.coral.opacity(0.12) }
            if isHovered { return palette.hoverBackground }
            return Color.clear
        }()

        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12.5, weight: .medium))
                if let title {
                    Text(title)
                        .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(fg)
            .padding(.horizontal, title == nil ? 9 : 11)
            .frame(height: 32)
            .contentShape(Capsule())
            .background(Capsule().fill(bg))
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(help)
        .accessibilityLabel(title ?? help)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct SidebarHistoryCard: View {
    let entry: CaptureHistoryEntry
    let image: NSImage?
    let isActive: Bool
    let palette: StudioPalette
    let onTap: () -> Void

    @State private var isHovered = false

    private var badgeLabel: String {
        let ext = entry.url.pathExtension.uppercased()
        if ext.isEmpty { return "PNG" }
        return ext == "JPEG" ? "JPG" : ext
    }

    private var badgeColor: Color {
        if CaptureHistory.isGIF(entry.url) { return palette.coral }
        if !CaptureHistory.isImage(entry.url) { return palette.accent }
        return Color(hex: "141416").opacity(0.78)
    }

    private var subtitleText: String {
        let time = entry.capturedAt.formatted(.relative(presentation: .numeric))
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: entry.url.path),
              let bytes = (attrs[.size] as? NSNumber)?.int64Value else {
            return time
        }
        return "\(time) · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.segmentBackground)
                        .frame(height: 74)
                        .overlay {
                            if let image {
                                Image(nsImage: image)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFill()
                            } else {
                                Image(systemName: CaptureHistory.isImage(entry.url) ? "photo" : "video")
                                    .font(.system(size: 16, weight: .light))
                                    .foregroundStyle(palette.textTertiary)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.hairline, lineWidth: 0.5)
                        )

                    Text(badgeLabel)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(badgeColor))
                        .padding(5)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.url.lastPathComponent)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(subtitleText)
                        .font(.system(size: 10))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.glassCardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill((isHovered || isActive) ? palette.hoverBackground : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isActive ? palette.accent : palette.glassSpecularRim,
                                lineWidth: isActive ? 1.5 : 0.5
                            )
                    )
                    .shadow(color: isActive ? palette.previewShadow.opacity(0.45) : .clear, radius: 5, y: 2)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(entry.url.lastPathComponent)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isActive)
    }
}

private struct VideoPreviewCard: View {
    let url: URL
    let palette: StudioPalette
    let toast: ToastPresenter
    let maxHeight: CGFloat

    @State private var aspectRatio: CGFloat = 16.0 / 9.0

    var body: some View {
        VStack(spacing: 10) {
            EmbeddedVideoPlayerView(url: url)
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxHeight: max(150, maxHeight - 172))
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 1)
                )
                .shadow(color: palette.previewShadow, radius: 24, y: 12)

            VideoStudioBar(url: url, palette: palette, toast: toast)
                .frame(maxWidth: 620)
        }
        .task(id: url) {
            let accessed = url.startAccessingSecurityScopedResource()
            let metadata = await CaptureThumbnail.videoMetadata(at: url)
            if accessed { url.stopAccessingSecurityScopedResource() }
            guard !Task.isCancelled, let metadata,
                  metadata.naturalSize.width > 1, metadata.naturalSize.height > 1 else { return }
            aspectRatio = metadata.naturalSize.width / metadata.naturalSize.height
        }
    }
}

private struct EmbeddedVideoPlayerView: NSViewRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.videoGravity = .resizeAspect
        view.allowsPictureInPicturePlayback = false
        context.coordinator.load(url: url, in: view)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        context.coordinator.load(url: url, in: nsView)
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        coordinator.teardown(in: nsView)
    }

    final class Coordinator {
        private var currentURL: URL?
        private var player: AVPlayer?

        func load(url: URL, in view: AVPlayerView) {
            guard currentURL != url else { return }
            teardown(in: view)
            currentURL = url
            let player = AVPlayer(url: url)
            player.actionAtItemEnd = .pause
            self.player = player
            view.player = player
        }

        func teardown(in view: AVPlayerView) {
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            view.player = nil
            player = nil
            currentURL = nil
        }

        deinit {
            player?.pause()
            player?.replaceCurrentItem(with: nil)
        }
    }
}

private struct AnimatedGIFView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        view.canDrawSubviewsIntoLayer = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateNSView(_ nsView: NSImageView, context: Context) {
        if context.coordinator.loadedURL != url {
            context.coordinator.loadedURL = url
            nsView.image = NSImage(contentsOf: url)
        }
        nsView.animates = true
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loadedURL: URL?
    }
}
