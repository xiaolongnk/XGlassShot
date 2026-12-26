import SwiftUI
import AppKit

@available(macOS 12.3, *)
struct CapturePreviewView: View {
    @ObservedObject var storageManager: StorageManager
    @ObservedObject var toast: ToastPresenter
    @Binding var showPreferences: Bool
    @ObservedObject private var overlayManager = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var historyManager = ClipboardRegisterManager.shared
    @ObservedObject private var shortcuts = ShortcutsManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var settings = SettingsPresentation.shared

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

    private var stripEntries: [CaptureHistoryEntry] {
        let entries = historyEntries
        guard !entries.isEmpty else { return [] }
        let count = min(5, entries.count)
        let current = historyManager.history.position(of: displayedURL) ?? 0
        let start = min(max(0, current - count / 2), max(0, entries.count - count))
        return Array(entries[start..<(start + count)])
    }

    private var stripRequestURLs: [URL] {
        stripEntries.map(\.url)
    }

    var body: some View {
        GeometryReader { geometry in
            let theme = appearance.theme
            let compact = geometry.size.width <= 680
            let size = geometry.size
            ZStack {
                previewContent(theme: theme, size: size, compact: compact)

                if !compact && !historyEntries.isEmpty {
                    arrowsOverlay(theme: theme, size: size)
                }

                if !historyEntries.isEmpty {
                    filmstrip(theme: theme)
                        .padding(.bottom, 76)
                        .frame(width: size.width, height: size.height, alignment: .bottom)
                }

                dock(theme: theme, compact: compact)
                    .padding(.bottom, 16)
                    .frame(width: size.width, height: size.height, alignment: .bottom)
            }
            .frame(width: size.width, height: size.height)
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
        .task(id: stripRequestURLs) {
            for url in stripRequestURLs {
                historyManager.requestHistoryThumbnail(for: url)
            }
        }
        .onChange(of: overlayManager.pendingPostAction) { _, _ in consumePostAction() }
        .onChange(of: displayedURL) { _, _ in
            showOCRPopover = false
            extractedText = nil
        }
        .onAppear { consumePostAction() }
    }

    // MARK: - Luminous stage

    @ViewBuilder
    private func previewContent(theme: GlassTheme, size: CGSize, compact: Bool) -> some View {
        let horizontal: CGFloat = compact ? 14 : 62
        let top: CGFloat = compact ? 14 : 20
        let bottom: CGFloat = compact ? 120 : 124
        let contentHeight = max(0, size.height - top - bottom)
        let contentWidth = max(0, size.width - horizontal * 2)
        let previewWidth = min(contentWidth, 570)

        ZStack {
            if isGIF, let url = displayedURL {
                gifPreview(url: url, theme: theme)
                    .accessibilityLabel("Capture preview".localized)
            } else if let image = previewThumbnail {
                previewImage(image)
                    .onDrag {
                        guard let url = displayedURL else { return NSItemProvider() }
                        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
                    }
                    .accessibilityLabel("Capture preview".localized)
            } else if isLoadingPreview {
                ProgressView().controlSize(.small)
            } else {
                emptyState(theme: theme)
            }
        }
        .frame(width: previewWidth, height: contentHeight)
        .frame(width: size.width, height: size.height)
        .offset(y: (top - bottom) / 2)
    }

    private func gifPreview(url: URL, theme: GlassTheme) -> some View {
        let sizeText = fileSizeString(for: url)
        return ZStack(alignment: .topLeading) {
            AnimatedGIFView(url: url)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
                )
                .compositingGroup()
                .shadow(color: Color(hex: "0f172a").opacity(0.22), radius: 32, y: 26)
                .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }

            HStack(spacing: 5) {
                Text("GIF")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                if let sizeText {
                    Text("·")
                        .opacity(0.6)
                    Text(sizeText)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                }
            }
            .foregroundStyle(theme.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                GlassSurfaceBackground(
                    shape: Capsule(),
                    fill: theme.glassDock,
                    border: theme.glassBorder,
                    specularTop: theme.glassSpecularTop,
                    specularBottom: theme.glassSpecularBottom,
                    frosted: true
                )
            )
            .padding(10)
        }
    }

    private func fileSizeString(for url: URL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let bytes = (attrs[.size] as? NSNumber)?.int64Value else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    @ViewBuilder
    private func previewImage(_ image: NSImage) -> some View {
        if isBeautified {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(0.32), radius: 22, y: 20)
                .padding(22)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(
                            LinearGradient(colors: [Color(hex: "38bdf8"), Color(hex: "818cf8"), Color(hex: "f472b6")],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [Color.white.opacity(0.6), .clear],
                                           startPoint: .top, endPoint: .bottom),
                            lineWidth: 1.5
                        )
                )
                .compositingGroup()
                .shadow(color: Color(red: 99 / 255, green: 102 / 255, blue: 241 / 255).opacity(0.35),
                        radius: 36, y: 30)
        } else {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
                )
                .compositingGroup()
                .shadow(color: Color(hex: "0f172a").opacity(0.22), radius: 32, y: 26)
        }
    }

    private func emptyState(theme: GlassTheme) -> some View {
        VStack(spacing: 12) {
            Image(systemName: displayedURL == nil ? "viewfinder" : "photo")
                .font(.system(size: 36, weight: .ultraLight))
                .foregroundStyle(theme.textSecondary)
                .accessibilityHidden(true)
            VStack(spacing: 5) {
                Text(displayedURL == nil ? "Your next great capture".localized : "Preview unavailable".localized)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                Text("Choose an area on any display".localized)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textSecondary)
            }
            Text("⌘ ⇧ 2")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(theme.chip))
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .background(
            GlassSurfaceBackground(
                shape: RoundedRectangle(cornerRadius: 18, style: .continuous),
                fill: theme.glass,
                border: theme.glassBorder,
                specularTop: theme.glassSpecularTop,
                specularBottom: theme.glassSpecularBottom
            )
        )
        .padding(20)
    }

    // MARK: - Crystal navigation arrows

    @ViewBuilder
    private func arrowsOverlay(theme: GlassTheme, size: CGSize) -> some View {
        HStack {
            GlassArrowButton(title: "Previous image".localized, icon: .chevronLeft) {
                historyManager.browse(.older, from: displayedURL)
            }
            .disabled(!historyManager.canBrowse(.older, from: displayedURL))
            Spacer()
            GlassArrowButton(title: "Next image".localized, icon: .chevronRight) {
                historyManager.browse(.newer, from: displayedURL)
            }
            .disabled(!historyManager.canBrowse(.newer, from: displayedURL))
        }
        .padding(.horizontal, 16)
        .frame(width: size.width)
        .offset(y: max(0, size.height * 0.43 - 18))
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    // MARK: - Crystal filmstrip scrubber

    private func filmstrip(theme: GlassTheme) -> some View {
        let position = historyManager.history.position(of: displayedURL) ?? 0
        return HStack(spacing: 6) {
            ForEach(stripEntries) { entry in
                FilmstripThumb(
                    entry: entry,
                    image: historyManager.historyThumbnail(for: entry.url),
                    isActive: displayedURL.map { CaptureHistory.normalizedURL($0) == entry.url } ?? false,
                    theme: theme,
                    onTap: { historyManager.preview(entry.url) }
                )
            }
            Text("\(position + 1) / \(historyEntries.count)")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.textSecondary)
                .padding(.leading, 6)
                .padding(.trailing, 3)
                .fixedSize()
                .accessibilityLabel("Capture history".localized)
                .accessibilityValue("\(position + 1) / \(historyEntries.count)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            GlassSurfaceBackground(
                shape: RoundedRectangle(cornerRadius: 14, style: .continuous),
                fill: theme.glass,
                border: theme.glassBorder,
                specularTop: theme.glassSpecularTop,
                specularBottom: theme.glassSpecularBottom,
                shadow1: theme.filmstripShadow,
                frosted: true
            )
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Floating dock

    private func separator(theme: GlassTheme) -> some View {
        Rectangle()
            .fill(theme.divider)
            .frame(width: 1, height: 18)
            .padding(.horizontal, 3)
    }

    private func dock(theme: GlassTheme, compact: Bool) -> some View {
        let url = displayedURL
        let showRecordingPrimary = url != nil && !isImage
        let primaryTitle = showRecordingPrimary
            ? "Open recording".localized
            : (isGIF ? "Copy GIF".localized : "Copy".localized)
        let primaryIcon: GlassIcon = showRecordingPrimary ? .play : .copy
        let primaryHelp = showRecordingPrimary
            ? "Open recording".localized
            : (isGIF ? "Copy GIF".localized : "Copy image".localized)

        return HStack(spacing: 4) {
            GlassDockButton(kind: .primary, help: primaryHelp, action: {
                guard let url else { return }
                if isImage { copyImage(at: url) } else { NSWorkspace.shared.open(url) }
            }) {
                HStack(spacing: 6) {
                    GlassIconView(icon: primaryIcon, size: 15)
                    Text(primaryTitle)
                    if !showRecordingPrimary && !compact {
                        Text("⌘C")
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .opacity(0.55)
                    }
                }
            }
            .disabled(url == nil || (isImage && !isGIF && previewThumbnail == nil))

            if showRecordingPrimary, let url {
                GlassDockButton(kind: .normal, help: "Export GIF".localized, action: {
                    gifExport = ExportRequest(url: url)
                }) {
                    HStack(spacing: 6) {
                        GlassIconView(icon: .gif, size: 15)
                        Text("Export GIF".localized)
                    }
                }
            }

            GlassDockButton(kind: .normal, help: "Copy Path".localized, action: {
                guard let url else { return }
                copyPath(at: url)
            }) {
                HStack(spacing: 6) {
                    GlassIconView(icon: .link, size: 15)
                    if !compact {
                        Text("Path".localized)
                        Text("⌘⇧C")
                            .font(.system(size: 10, weight: .regular, design: .monospaced))
                            .opacity(0.55)
                    }
                }
            }
            .disabled(url == nil)

            separator(theme: theme)

            GlassDockButton(kind: .normal, help: "OCR".localized, action: { runOCR() }) {
                HStack(spacing: 6) {
                    GlassIconView(icon: .ocr, size: 15)
                    if !compact { Text("OCR".localized) }
                }
            }
            .disabled(url == nil || isExtracting)
            .popover(isPresented: $showOCRPopover, arrowEdge: .bottom) { ocrPopoverContent }

            if isImage && !isGIF, let url {
                GlassDockButton(kind: isBeautified ? .active : .normal,
                                help: "Beautify".localized,
                                action: {
                                    isBeautified.toggle()
                                    beautifulExport = ExportRequest(url: url)
                                }) {
                    HStack(spacing: 6) {
                        GlassIconView(icon: .sparkle, size: 15)
                        if !compact { Text("Beautify".localized) }
                    }
                }
            }

            separator(theme: theme)

            GlassDockButton(kind: .iconOnly, help: "reveal_file".localized, action: {
                guard let url else { return }
                NSWorkspace.shared.activateFileViewerSelecting([url])
                toast.show("Revealed in Finder".localized)
            }) {
                GlassIconView(icon: .folder, size: 15)
            }
            .disabled(url == nil)

            GlassDockButton(kind: .iconOnly, danger: true, help: "Move to Trash".localized, action: {
                guard let url else { return }
                moveToTrash(url)
            }) {
                GlassIconView(icon: .trash, size: 15)
            }
            .disabled(url == nil || isTrashing)

            GlassDockButton(kind: .iconOnly, help: "Capture Preferences".localized, action: {
                withAnimation(.easeOut(duration: 0.16)) { showPreferences.toggle() }
            }) {
                GlassIconView(icon: .ellipsis, size: 15)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(
            GlassSurfaceBackground(
                shape: Capsule(),
                fill: theme.glassDock,
                border: theme.glassBorder,
                specularTop: theme.glassSpecularTop,
                specularBottom: theme.glassSpecularBottom,
                shadow1: theme.dockShadows.first,
                shadow2: theme.dockShadows.count > 1 ? theme.dockShadows[1] : nil,
                frosted: true
            )
        )
        .fixedSize(horizontal: true, vertical: false)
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

    // MARK: - OCR

    @ViewBuilder
    private var ocrPopoverContent: some View {
        let theme = appearance.theme
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Extracted Text".localized)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)
                Spacer()
                if let text = extractedText, !text.isEmpty {
                    Button("Copy".localized) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        showOCRPopover = false
                    }
                    .buttonStyle(PlainButtonStyle())
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(theme.activeForeground)
                }
            }
            if let text = extractedText {
                if text.isEmpty {
                    Text("No text found in this image.".localized)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                } else {
                    ScrollView {
                        Text(text)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(theme.textPrimary)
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

private struct FilmstripThumb: View {
    let entry: CaptureHistoryEntry
    let image: NSImage?
    let isActive: Bool
    let theme: GlassTheme
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onTap) {
            Group {
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    LinearGradient(colors: placeholderColors,
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(width: 38, height: 24)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isActive ? theme.textPrimary : Color.white.opacity(0.5), lineWidth: 1.5)
            )
            .opacity(isActive ? 1 : (isHovered ? 0.96 : 0.68))
            .scaleEffect(isActive ? 1.1 : 1)
            .offset(y: isHovered && !isActive ? -1 : 0)
            .shadow(color: isActive ? Color(hex: "0f172a").opacity(0.20) : .clear, radius: 6, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(GlassPressButtonStyle())
        .focusEffectDisabled()
        .help(entry.url.lastPathComponent)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
        .animation(.easeOut(duration: 0.16), value: isActive)
    }

    private var placeholderColors: [Color] {
        let gradients = theme.placeholderGradients
        let index = abs(entry.url.path.hashValue) % gradients.count
        return gradients[index]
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
