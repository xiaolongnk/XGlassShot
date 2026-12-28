import SwiftUI
import AppKit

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
        }
        .onAppear { consumePostAction() }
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
        let top: CGFloat = compact ? 20 : 34
        let bottom: CGFloat = 88
        let contentHeight = max(0, size.height - top - bottom)
        let contentWidth = max(0, size.width - horizontal * 2)

        ZStack {
            if isGIF, let url = displayedURL {
                gifPreview(url: url, palette: palette)
                    .accessibilityLabel("Capture preview".localized)
            } else if let image = previewThumbnail {
                previewImage(image, palette: palette)
                    .onDrag {
                        guard let url = displayedURL else { return NSItemProvider() }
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
        if isBeautified {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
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
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 1)
                )
                .shadow(color: palette.previewShadow, radius: 24, y: 12)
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
        let isRecordingFile = url != nil && !isImage
        let copyTitle = isRecordingFile
            ? "Open recording".localized
            : (isGIF ? "Copy GIF".localized : "Copy".localized)
        let copyIcon = isRecordingFile ? "play.fill" : "doc.on.doc"
        let copyHelp = isRecordingFile
            ? "Open recording".localized
            : (isGIF ? "Copy GIF".localized : "Copy image".localized)

        return HStack(spacing: 2) {
            PillActionButton(
                title: copyTitle,
                systemImage: copyIcon,
                palette: palette,
                help: copyHelp
            ) {
                guard let url else { return }
                if isImage { copyImage(at: url) } else { NSWorkspace.shared.open(url) }
            }
            .disabled(url == nil || (isImage && !isGIF && previewThumbnail == nil))

            if isRecordingFile, let url {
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
