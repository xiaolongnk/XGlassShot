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

        if CaptureHistory.isImage(url),
           let dims = imageDimensions(for: url) {
            parts.append("\(Int(dims.width))×\(Int(dims.height))")
        } else {
            parts.append(shortcuts.captureQuality == .high ? "2×" : "1×")
        }

        return parts.joined(separator: " · ")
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
            let compact = width <= 1120
            let showBadge = width >= 980
            let showThemeBar = width >= 860
            HStack(spacing: 8) {
                // Left zone: traffic-light clearance + primary capture segmented pill
                HStack(spacing: 8) {
                    Color.clear
                        .frame(width: 68, height: 1)

                    captureSegmentedControl(palette: palette, compact: compact)
                }
                .fixedSize(horizontal: true, vertical: false)

                // Center zone: active filename + crisp pill metadata badge
                Spacer(minLength: 4)
                DocumentTitleControl(
                    url: displayedURL,
                    badge: metadataBadgeText,
                    maxNameWidth: compact ? 160 : 220,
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
            .background {
                ZStack {
                    if !reduceTransparency {
                        Rectangle().fill(.ultraThinMaterial)
                    }
                    palette.toolbarBackground
                }
            }
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(palette.hairline)
                    .frame(height: 1)
            }
        }
        .frame(height: CompactWindowSizing.topBarHeight)
    }

    private func copyDisplayedPath() {
        guard let url = displayedURL else { return }
        guard CapturePathClipboard.copyPath(of: url) else { return }
        toast.show("Path copied".localized + ": " + CapturePathClipboard.abbreviatedPath(of: url))
    }

    @ViewBuilder
    private func captureSegmentedControl(palette: StudioPalette, compact: Bool) -> some View {
        let isGIFMode = shortcuts.recordingFormat == .gif
        let isRecordingMOV = overlay.isRecording && !isGIFMode
        let isRecordingGIF = overlay.isRecording && isGIFMode

        HStack(spacing: 2) {
            // Screenshot + display chooser
            HStack(spacing: 0) {
                SegmentCaptureButton(
                    title: "Screenshot".localized,
                    shortcutHint: AppShortcut.captureScreenshot.shortcutText,
                    systemImage: "viewfinder",
                    showCoralDot: false,
                    isActive: false,
                    isPulsing: false,
                    palette: palette,
                    help: AppShortcut.captureScreenshot.hint,
                    isDisabled: overlay.isBusy
                ) {
                    overlay.showScreenshotOverlay()
                }

                DisplayChooserMenu(isDisabled: overlay.isBusy, palette: palette)
            }

            // Record MOV
            SegmentCaptureButton(
                title: isRecordingMOV ? "Stop Recording".localized : (compact ? "MOV" : "Record MOV".localized),
                shortcutHint: (compact || isRecordingMOV) ? nil : AppShortcut.captureZone.shortcutText,
                systemImage: isRecordingMOV ? "stop.fill" : "video",
                showCoralDot: isRecordingMOV,
                isActive: !isGIFMode && !overlay.isRecording ? false : isRecordingMOV,
                isPulsing: isRecordingMOV,
                palette: palette,
                help: isRecordingMOV ? "Stop Recording".localized : AppShortcut.captureZone.hint,
                isDisabled: overlay.isBusy && !overlay.isRecording
            ) {
                if overlay.isRecording {
                    Task { await overlay.stopRecording() }
                } else {
                    shortcuts.recordingFormat = .mov
                    overlay.showSelectionOverlay()
                }
            }

            // Record GIF
            SegmentCaptureButton(
                title: isRecordingGIF ? "Stop Recording".localized : (compact ? "GIF" : "Record GIF".localized),
                shortcutHint: (compact || isRecordingGIF) ? nil : AppShortcut.captureGIF.shortcutText,
                systemImage: nil,
                showCoralDot: true,
                isActive: isGIFMode || isRecordingGIF,
                isPulsing: isRecordingGIF,
                palette: palette,
                help: isRecordingGIF ? "Stop Recording".localized : "Record GIF".localized,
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
}

private struct SegmentCaptureButton: View {
    let title: String
    let shortcutHint: String?
    let systemImage: String?
    let showCoralDot: Bool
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
            HStack(spacing: 4) {
                if showCoralDot {
                    Circle()
                        .fill(palette.coral)
                        .frame(width: 7, height: 7)
                        .opacity(isPulsing ? (pulse ? 0.45 : 1.0) : 1.0)
                        .scaleEffect(isPulsing ? (pulse ? 0.85 : 1.0) : 1.0)
                        .onAppear {
                            if isPulsing {
                                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                                    pulse = true
                                }
                            }
                        }
                        .onChange(of: isPulsing) { _, active in
                            if active {
                                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                                    pulse = true
                                }
                            } else {
                                withAnimation(.easeOut(duration: 0.15)) { pulse = false }
                            }
                        }
                } else if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11.5, weight: .medium))
                }

                Text(title)
                    .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if let shortcutHint {
                    Text(shortcutHint)
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .foregroundStyle(isActive || isHovered ? palette.textPrimary : palette.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .fixedSize(horizontal: true, vertical: false)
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
        .help(help)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isActive)
    }
}

private struct DisplayChooserMenu: View {
    let isDisabled: Bool
    let palette: StudioPalette
    @State private var isHovered = false
    @ObservedObject private var overlay = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        Menu {
            Button("Any display".localized) { overlay.showScreenshotOverlay() }
            Divider()
            ForEach(NSScreen.screens, id: \.displayIdentifier) { screen in
                Button(screen.localizedName) { overlay.showScreenshotOverlay(on: screen) }
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 16, height: 22)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(isHovered ? palette.hoverBackground : Color.clear)
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .focusEffectDisabled()
        .fixedSize()
        .disabled(isDisabled)
        .accessibilityLabel("Choose a display".localized)
        .help("Choose a display".localized)
        .onHover { isHovered = $0 }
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
