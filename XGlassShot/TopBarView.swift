import SwiftUI
import AppKit

/// Unified 54pt refractive Liquid Glass top bar for the v3 window.
struct TopBarView: View {
    @Binding var showPreferences: Bool
    @ObservedObject var toast: ToastPresenter
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var history = ClipboardRegisterManager.shared
    @ObservedObject private var shortcuts = ShortcutsManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var overlay = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared

    private var displayedURL: URL? { history.previewURL ?? storage.lastCaptureURL }

    private var specText: String {
        guard let url = displayedURL else { return "" }
        let ext = url.pathExtension.uppercased()
        let scale = shortcuts.captureQuality == .high ? "2×" : "1×"
        return ext.isEmpty ? scale : "\(ext) · \(scale)"
    }

    var body: some View {
        GeometryReader { geometry in
            let theme = appearance.theme
            let compact = geometry.size.width <= 680
            ZStack {
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: 72, height: 1)
                    Spacer(minLength: 8)
                    topRightControls(theme: theme)
                }
                .padding(.horizontal, 18)
                DocumentTitleButton(
                    url: displayedURL,
                    spec: specText,
                    maxNameWidth: compact ? 92 : 195,
                    showSpec: !compact,
                    action: copyDisplayedPath
                )
            }
            .frame(width: geometry.size.width, height: 54)
            .background(TopBarBackground(theme: theme))
        }
        .frame(height: 54)
    }

    private func copyDisplayedPath() {
        guard let url = displayedURL else { return }
        guard CapturePathClipboard.copyPath(of: url) else { return }
        toast.show("Path copied".localized + ": " + CapturePathClipboard.abbreviatedPath(of: url))
    }

    @ViewBuilder
    private func topRightControls(theme: GlassTheme) -> some View {
        HStack(spacing: 7) {
            HStack(spacing: 0) {
                TopBarCapButton(
                    icon: .capture,
                    recordDot: false,
                    isRecording: false,
                    title: "Capture".localized,
                    help: AppShortcut.captureScreenshot.hint,
                    isDisabled: overlay.isBusy,
                    action: { overlay.showScreenshotOverlay() }
                )
                DisplayChooserMenu(isDisabled: overlay.isBusy)
                TopBarCapButton(
                    icon: nil,
                    recordDot: true,
                    isRecording: overlay.isRecording,
                    title: overlay.isRecording ? "Stop Recording".localized : "Record".localized,
                    help: overlay.isRecording ? "Stop Recording".localized : AppShortcut.captureZone.hint,
                    isDisabled: overlay.isBusy && !overlay.isRecording,
                    action: {
                        if overlay.isRecording { Task { await overlay.stopRecording() } }
                        else { overlay.showSelectionOverlay() }
                    }
                )
            }
            .padding(2.5)
            .background(
                GlassSurfaceBackground(
                    shape: Capsule(),
                    fill: theme.glass,
                    border: theme.glassBorder,
                    specularTop: theme.glassSpecularTop,
                    specularBottom: theme.glassSpecularBottom,
                    shadow1: theme.capturePillShadow,
                    frosted: true
                )
            )

            SettingsRoundButton(isOpen: showPreferences) {
                withAnimation(.easeOut(duration: 0.16)) { showPreferences.toggle() }
            }
        }
    }
}

private struct TopBarBackground: View {
    let theme: GlassTheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if !reduceTransparency {
                Rectangle().fill(.ultraThinMaterial)
            }
            theme.glass
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [theme.glassSpecularTop, theme.glassSpecularTop.opacity(0)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 1.5)
                Spacer(minLength: 0)
                theme.glassBorder.frame(height: 1)
            }
        }
    }
}

private struct DocumentTitleButton: View {
    let url: URL?
    let spec: String
    let maxNameWidth: CGFloat
    let showSpec: Bool
    let action: () -> Void

    @State private var isHovered = false
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        let theme = appearance.theme
        Button(action: action) {
            HStack(spacing: 8) {
                Text(url?.lastPathComponent ?? "Ready to capture".localized)
                    .font(.system(size: 13, weight: .semibold))
                    .kerning(-0.13)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: url == nil ? nil : maxNameWidth, alignment: .center)
                if showSpec, url != nil {
                    Text(spec)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(theme.chip))
                        .fixedSize()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .contentShape(Capsule())
            .background(Capsule().fill(isHovered ? theme.glassHi : Color.clear))
        }
        .buttonStyle(GlassPressButtonStyle())
        .focusEffectDisabled()
        .disabled(url == nil)
        .help(url == nil ? "Ready to capture".localized : "Click to copy file path".localized)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

private struct TopBarCapButton: View {
    let icon: GlassIcon?
    let recordDot: Bool
    let isRecording: Bool
    let title: String
    let help: String
    let isDisabled: Bool
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @ObservedObject private var appearance = AppAppearance.shared

    var body: some View {
        let theme = appearance.theme
        Button(action: action) {
            HStack(spacing: 5) {
                if recordDot {
                    if isRecording {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(Color(hex: "ef4444"))
                            .frame(width: 7, height: 7)
                            .shadow(color: Color(hex: "ef4444").opacity(0.6), radius: 3)
                    } else {
                        Circle()
                            .fill(Color(hex: "ef4444"))
                            .frame(width: 7, height: 7)
                            .shadow(color: Color(hex: "ef4444").opacity(0.6), radius: 3)
                    }
                } else if let icon {
                    GlassIconView(icon: icon, size: 15)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(theme.textPrimary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .contentShape(Capsule())
            .background(Capsule().fill(isHovered ? theme.glassHi : Color.clear))
            .overlay(Capsule().strokeBorder(theme.textPrimary.opacity(isFocused ? 0.35 : 0), lineWidth: 1))
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .disabled(isDisabled)
        .help(help)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

private struct DisplayChooserMenu: View {
    let isDisabled: Bool
    @State private var isHovered = false
    @ObservedObject private var overlay = OverlayManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var localization = LocalizationManager.shared

    var body: some View {
        let theme = appearance.theme
        Menu {
            Button("Any display".localized) { overlay.showScreenshotOverlay() }
            Divider()
            ForEach(NSScreen.screens, id: \.displayIdentifier) { screen in
                Button(screen.localizedName) { overlay.showScreenshotOverlay(on: screen) }
            }
        } label: {
            GlassIconView(icon: .chevronDown, size: 9)
                .foregroundStyle(theme.textSecondary)
                .frame(width: 14, height: 24)
                .contentShape(Rectangle())
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHovered ? theme.glassHi : Color.clear)
                )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(isDisabled)
        .accessibilityLabel("Choose a display".localized)
        .help("Choose a display".localized)
        .onHover { isHovered = $0 }
    }
}

private struct SettingsRoundButton: View {
    let isOpen: Bool
    let action: () -> Void
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @ObservedObject private var appearance = AppAppearance.shared

    var body: some View {
        let theme = appearance.theme
        Button(action: action) {
            GlassIconView(icon: .gear, size: 15)
                .foregroundStyle(theme.textPrimary)
                .frame(width: 32, height: 32)
                .contentShape(Circle())
                .background(
                    GlassSurfaceBackground(
                        shape: Circle(),
                        fill: (isHovered || isOpen) ? theme.glassHi : theme.glass,
                        border: theme.glassBorder,
                        specularTop: theme.glassSpecularTop,
                        specularBottom: theme.glassSpecularBottom,
                        shadow1: theme.capturePillShadow,
                        frosted: true
                    )
                )
                .overlay(Circle().strokeBorder(theme.textPrimary.opacity(isFocused ? 0.35 : 0), lineWidth: 1))
                .scaleEffect(isHovered ? 1.04 : 1)
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .accessibilityLabel("Settings".localized)
        .help("Settings".localized)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}
