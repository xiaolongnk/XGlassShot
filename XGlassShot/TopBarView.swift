import SwiftUI
import AppKit

/// Unified 3-zone 52pt macOS Sequoia toolbar:
/// - Left: Primary capture segmented controls (`Screenshot`, `Record MOV`, `Record GIF`)
/// - Center: Active capture filename + crisp pill metadata badge (`PNG` / `MOV` / `GIF` + size/dimensions)
/// - Right: Collapsible History Sidebar toggle, Light/Dark quick toggle, and single Settings Gear
struct TopBarView: View {
    @Binding var showSidebar: Bool
    @Binding var showTextRail: Bool
    @ObservedObject var toast: ToastPresenter

    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var history = ClipboardRegisterManager.shared
    @ObservedObject private var shortcuts = ShortcutsManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var overlay = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var videoMetadataCache: [URL: CaptureThumbnail.VideoMetadata] = [:]

    private var displayedURL: URL? { history.previewURL ?? storage.lastCaptureURL }

    private var metadataBadgeText: String {
        guard let url = displayedURL else { return "" }
        let ext = url.pathExtension.uppercased()
        var parts: [String] = []
        if !ext.isEmpty { parts.append(ext) }

        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let bytes = (attrs[.size] as? NSNumber)?.int64Value {
            parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
        }

        if CaptureHistory.isVideo(url) {
            if let metadata = videoMetadataCache[url] {
                if metadata.duration > 0 {
                    parts.append(Self.durationText(metadata.duration))
                } else if metadata.naturalSize.width > 0, metadata.naturalSize.height > 0 {
                    parts.append("\(Int(metadata.naturalSize.width))×\(Int(metadata.naturalSize.height))")
                }
            }
        } else if CaptureHistory.isImage(url),
                  let dims = imageDimensions(for: url) {
            parts.append("\(Int(dims.width))×\(Int(dims.height))")
        } else {
            parts.append(shortcuts.captureQuality == .ultra4k ? "4K" : "1080p")
        }

        return parts.joined(separator: " · ")
    }

    private static func durationText(_ seconds: TimeInterval) -> String {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        let total = Int(safe.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remainingSeconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%d:%02d", minutes, remainingSeconds)
    }

    private func loadVideoMetadataIfNeeded() async {
        guard let url = displayedURL, CaptureHistory.isVideo(url), videoMetadataCache[url] == nil else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        let metadata = await CaptureThumbnail.videoMetadata(at: url)
        if accessed { url.stopAccessingSecurityScopedResource() }
        guard !Task.isCancelled, let metadata else { return }
        videoMetadataCache[url] = metadata
    }

    private func imageDimensions(for url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
              w > 0, h > 0 else {
            return nil
        }
        return CGSize(width: w, height: h)
    }

    var body: some View {
        let palette = StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
        GeometryReader { geometry in
            let width = geometry.size.width
            let showBadge = width >= 980
            let showThemeBar = width >= 860
            HStack(spacing: 8) {
                // Left zone: traffic-light clearance + primary capture segmented pill
                HStack(spacing: 8) {
                    Color.clear
                        .frame(width: 68, height: 1)

                    captureSegmentedControl(palette: palette)
                }
                .fixedSize(horizontal: true, vertical: false)

                // Center zone: active filename + crisp pill metadata badge
                Spacer(minLength: 4)
                DocumentTitleControl(
                    url: displayedURL,
                    badge: metadataBadgeText,
                    maxNameWidth: min(360, max(160, width - 400)),
                    showBadge: showBadge && displayedURL != nil,
                    palette: palette,
                    action: copyDisplayedPath
                )
                Spacer(minLength: 4)

                // Right zone: Ontide 6-theme swatch pill bar + History sidebar toggle + Appearance quick toggle + Single Settings gear
                HStack(spacing: 4) {
                    if showThemeBar {
                        GlassThemePillBar(palette: palette)
                    }

                    ToolbarIconButton(
                        systemName: "sidebar.left",
                        isActive: showSidebar,
                        palette: palette,
                        help: (showSidebar ? "Hide history" : "Show history").localized
                    ) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                            showSidebar.toggle()
                        }
                    }

                    ToolbarIconButton(
                        systemName: "sidebar.right",
                        isActive: showTextRail,
                        palette: palette,
                        help: (showTextRail ? "Hide clipboard" : "Show clipboard").localized
                    ) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                            showTextRail.toggle()
                        }
                    }

                    ToolbarIconButton(
                        systemName: colorScheme == .dark ? "sun.max" : "moon",
                        isActive: false,
                        palette: palette,
                        help: "Toggle appearance".localized
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            appearance.mode = (colorScheme == .dark) ? .light : .dark
                        }
                    }

                    ToolbarIconButton(
                        systemName: "gearshape",
                        isActive: SettingsPresentation.shared.isPresented,
                        palette: palette,
                        help: "Settings".localized
                    ) {
                        SettingsPresentation.shared.show()
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .frame(width: geometry.size.width, height: CompactWindowSizing.topBarHeight)
            .background { toolbarGlassBackground(palette: palette) }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(reduceTransparency ? palette.hairline : palette.glassDivider)
                    .frame(height: 0.5)
            }
        }
        .frame(height: CompactWindowSizing.topBarHeight)
        .task(id: displayedURL) {
            await loadVideoMetadataIfNeeded()
        }
    }

    @ViewBuilder
    private func toolbarGlassBackground(palette: StudioPalette) -> some View {
        let solid = reduceTransparency || appearance.transparency <= 0.0001
        ZStack {
            if solid {
                palette.windowBackground
            } else {
                GlassView(
                    material: palette.isDark ? .hudWindow : .popover,
                    blendingMode: .behindWindow
                )
                palette.toolbarGlassVeil
                    .opacity(max(0.25, 1.0 - appearance.transparency))
            }
        }
    }

    private func copyDisplayedPath() {
        guard let url = displayedURL else { return }
        guard CapturePathClipboard.copyPath(of: url) else { return }
        toast.show("Path copied".localized + ": " + CapturePathClipboard.abbreviatedPath(of: url))
    }

    @ViewBuilder
    private func captureSegmentedControl(palette: StudioPalette) -> some View {
        let isGIFMode = shortcuts.recordingFormat == .gif
        let isRecordingMOV = overlay.isRecording && !isGIFMode
        let isRecordingGIF = overlay.isRecording && isGIFMode

        HStack(spacing: 2) {
            // Screenshot — pure viewfinder icon segment. Per-display capture
            // stays available from the context menu without a visible chevron.
            SegmentCaptureButton(
                systemImage: "viewfinder",
                width: captureSegmentWidth,
                isActive: false,
                isPulsing: false,
                palette: palette,
                help: shortcuts.shortcutTooltip(for: .captureScreenshot, customizeHint: true),
                isDisabled: overlay.isBusy
            ) {
                overlay.showScreenshotOverlay()
            }
            .contextMenu {
                Button("Any display".localized) { overlay.showScreenshotOverlay() }
                Divider()
                ForEach(NSScreen.screens, id: \.displayIdentifier) { screen in
                    Button(screen.localizedName) { overlay.showScreenshotOverlay(on: screen) }
                }
            }

            // Record MOV — equal-width icon segment
            SegmentCaptureButton(
                systemImage: isRecordingMOV ? "stop.fill" : "video",
                width: captureSegmentWidth,
                isActive: isRecordingMOV,
                isPulsing: isRecordingMOV,
                palette: palette,
                help: isRecordingMOV ? "Stop Recording".localized : shortcuts.shortcutTooltip(for: .captureZone),
                isDisabled: overlay.isBusy && !overlay.isRecording
            ) {
                if overlay.isRecording {
                    Task { await overlay.stopRecording() }
                } else {
                    shortcuts.recordingFormat = .mov
                    overlay.showSelectionOverlay()
                }
            }

            // Record GIF — equal-width icon segment (coral record glyph)
            SegmentCaptureButton(
                systemImage: isRecordingGIF ? "stop.fill" : "record.circle.fill",
                tint: palette.coral,
                width: captureSegmentWidth,
                isActive: isGIFMode || isRecordingGIF,
                isPulsing: isRecordingGIF,
                palette: palette,
                help: isRecordingGIF ? "Stop Recording".localized : shortcuts.shortcutTooltip(for: .captureGIF),
                isDisabled: overlay.isBusy && !overlay.isRecording
            ) {
                if overlay.isRecording {
                    Task { await overlay.stopRecording() }
                } else {
                    shortcuts.recordingFormat = .gif
                    overlay.showSelectionOverlay()
                }
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.segmentBackground)
        )
    }

    private var captureSegmentWidth: CGFloat { 34 }
}

private struct SegmentCaptureButton: View {
    let systemImage: String
    var tint: Color? = nil
    let width: CGFloat
    let isActive: Bool
    let isPulsing: Bool
    let palette: StudioPalette
    let help: String
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovered = false
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(tint ?? (isActive || isHovered ? palette.textPrimary : palette.textSecondary))
                .opacity(tint != nil || isActive || isHovered ? 1.0 : 0.92)
                .opacity(isPulsing ? (pulse ? 0.45 : 1.0) : 1.0)
                .scaleEffect(isPulsing ? (pulse ? 0.86 : 1.0) : 1.0)
                .frame(width: width, height: 24)
                .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .background {
                    if isActive {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(palette.segmentActive)
                            .shadow(color: palette.segmentShadow, radius: 1.5, y: 1)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .strokeBorder(palette.hairline, lineWidth: 0.5)
                            )
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(palette.hoverBackground.opacity(0.6))
                    }
                }
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(isDisabled)
        .accessibilityLabel(help)
        .help(help)
        .onHover { isHovered = $0 }
        .onAppear {
            if isPulsing { startPulse() }
        }
        .onChange(of: isPulsing) { _, active in
            if active {
                startPulse()
            } else {
                withAnimation(.easeOut(duration: 0.15)) { pulse = false }
            }
        }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isActive)
    }

    private func startPulse() {
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
            pulse = true
        }
    }
}

private struct DocumentTitleControl: View {
    let url: URL?
    let badge: String
    let maxNameWidth: CGFloat
    let showBadge: Bool
    let palette: StudioPalette
    let action: () -> Void

    @State private var isHovered = false
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(url?.lastPathComponent ?? "Ready to capture".localized)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(
                        minWidth: nil,
                        idealWidth: nil,
                        maxWidth: url == nil ? nil : maxNameWidth,
                        alignment: .leading
                    )
                    .layoutPriority(1)

                if showBadge && !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule()
                                .fill(palette.segmentBackground)
                                .overlay(
                                    Capsule()
                                        .strokeBorder(palette.hairline, lineWidth: 0.5)
                                )
                        )
                        .fixedSize()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .contentShape(Capsule())
            .background(Capsule().fill(isHovered ? palette.hoverBackground : Color.clear))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(url == nil)
        .help(url == nil ? "Ready to capture".localized : "Click to copy file path".localized)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct ToolbarIconButton: View {
    let systemName: String
    let isActive: Bool
    let palette: StudioPalette
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(isActive ? palette.accent : (isHovered ? palette.textPrimary : palette.textSecondary))
                .frame(width: 30, height: 30)
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? palette.accentSoft : (isHovered ? palette.hoverBackground : Color.clear))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(isActive ? palette.accent.opacity(0.22) : Color.clear, lineWidth: 0.5)
                        )
                )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityLabel(help)
        .help(help)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isActive)
    }
}
