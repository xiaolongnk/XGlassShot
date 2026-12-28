import SwiftUI
import AppKit
import Combine
import ApplicationServices

@MainActor
final class OnboardingPresentation: ObservableObject {
    static let shared = OnboardingPresentation()

    @Published var isPresented = false

    private init() {}

    func presentIfNeeded() {
        if ProcessInfo.processInfo.environment["GLASSCAP_SHOW_ONBOARDING"] == "1" {
            show()
            return
        }
        guard !GlassCapPreferences.hasCompletedOnboarding() else { return }
        show()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        isPresented = true
    }

    func complete() {
        GlassCapPreferences.setOnboardingCompleted(true)
        isPresented = false
    }

    func markCompleted() {
        GlassCapPreferences.setOnboardingCompleted(true)
    }
}

/// First-run interactive 4-card frosted onboarding sheet.
struct GlassCapOnboardingView: View {
    @ObservedObject private var presentation = OnboardingPresentation.shared
    @ObservedObject private var permissions = PermissionManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var accessibilityGranted = AXIsProcessTrusted()

    private var palette: StudioPalette {
        StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
    }

    var body: some View {
        let palette = palette
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(palette: palette)

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(minimum: 240), spacing: 12, alignment: .top),
                        GridItem(.flexible(minimum: 240), spacing: 12, alignment: .top)
                    ],
                    spacing: 12
                ) {
                    captureCard(palette: palette)
                    recordCard(palette: palette)
                    clipboardCard(palette: palette)
                    permissionsCard(palette: palette)
                }

                HStack(spacing: 10) {
                    Text("Replay Onboarding".localized + " · " + "Settings".localized)
                        .font(.system(size: 10))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 8)
                    Button("Get Started".localized) {
                        presentation.complete()
                    }
                    .keyboardShortcut(.defaultAction)
                    .modifier(CaptureActionStyle(prominent: true))
                    .tint(palette.accent)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .frame(width: 660, height: 580)
        .background(palette.windowBackground)
        .preferredColorScheme(appearance.preferredColorScheme)
        .onAppear {
            permissions.updatePermissionStatus()
            accessibilityGranted = AXIsProcessTrusted()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.updatePermissionStatus()
            accessibilityGranted = AXIsProcessTrusted()
        }
        .onDisappear {
            presentation.markCompleted()
        }
    }

    private func header(palette: StudioPalette) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.beautifyGradient)
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 42, height: 42)
            .shadow(color: palette.accent.opacity(0.24), radius: 8, y: 3)

            VStack(alignment: .leading, spacing: 3) {
                Text("Welcome to GlassCap".localized)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("Screenshots, recording & clipboard history — all in one click.".localized)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func captureCard(palette: StudioPalette) -> some View {
        OnboardingCard(
            number: 1,
            icon: "viewfinder",
            title: "Capture, Beautify & OCR".localized,
            description: "Screenshot, one-click beautify, and instant OCR.".localized,
            palette: palette
        ) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.beautifyGradient)
                        .frame(width: 58, height: 38)
                    Image(systemName: "photo")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.75)
                )

                VStack(alignment: .leading, spacing: 5) {
                    OnboardingKeyRow(title: "Screenshot".localized, keys: AppShortcut.captureScreenshot.shortcutText, palette: palette)
                    HStack(spacing: 6) {
                        Label("Beautify".localized, systemImage: "sparkles")
                        Text("·").foregroundStyle(palette.textTertiary)
                        Label("OCR".localized, systemImage: "text.viewfinder")
                    }
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .labelStyle(.titleAndIcon)
                    .lineLimit(1)
                }
            }
        }
    }

    private func recordCard(palette: StudioPalette) -> some View {
        OnboardingCard(
            number: 2,
            icon: "record.circle",
            title: "One-Tap Record MOV & GIF".localized,
            description: "Global hotkeys work even while GlassCap is in the background.".localized,
            palette: palette
        ) {
            VStack(spacing: 6) {
                OnboardingActionRow(
                    title: "Record MOV".localized,
                    keys: AppShortcut.captureZone.shortcutText,
                    systemImage: "video",
                    palette: palette,
                    action: { startRecording(.mov) }
                )
                OnboardingActionRow(
                    title: "Record GIF".localized,
                    keys: AppShortcut.captureGIF.shortcutText,
                    systemImage: "record.circle",
                    palette: palette,
                    action: { startRecording(.gif) }
                )
            }
        }
    }

    private func clipboardCard(palette: StudioPalette) -> some View {
        OnboardingCard(
            number: 3,
            icon: "doc.on.clipboard",
            title: "Symmetric Image + Text Clipboard".localized,
            description: "Image history on the left, 200+ text clips on the right. One click copies; password-manager clips stay private.".localized,
            palette: palette
        ) {
            HStack(spacing: 6) {
                VStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(palette.segmentBackground)
                            .frame(width: 44, height: 18)
                            .overlay(Image(systemName: "photo").font(.system(size: 8)).foregroundStyle(palette.textTertiary))
                    }
                }
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.beautifyGradient.opacity(0.75))
                        .frame(width: 64, height: 40)
                    Image(systemName: "macwindow")
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(.white)
                }
                VStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(palette.segmentBackground)
                            .frame(width: 44, height: 18)
                            .overlay(
                                HStack(spacing: 2) {
                                    ForEach(0..<3, id: \.self) { _ in
                                        Capsule().fill(palette.textTertiary.opacity(0.65)).frame(width: 8, height: 2)
                                    }
                                }
                            )
                    }
                }
                Text("200+")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(palette.accentSoft)
                            .overlay(Capsule().strokeBorder(palette.accent.opacity(0.25), lineWidth: 0.5))
                    )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func permissionsCard(palette: StudioPalette) -> some View {
        OnboardingCard(
            number: 4,
            icon: "lock.shield",
            title: "Quick Permissions Setup".localized,
            description: "Check status, then jump straight to System Settings.".localized,
            palette: palette
        ) {
            VStack(spacing: 5) {
                OnboardingPermissionRow(
                    title: "Screen Recording".localized,
                    granted: permissions.hasPermission,
                    palette: palette,
                    action: { permissions.openSystemSettings() }
                )
                OnboardingPermissionRow(
                    title: "Accessibility".localized,
                    granted: accessibilityGranted,
                    palette: palette,
                    action: openAccessibilitySettings
                )
            }
        }
    }

    private func startRecording(_ format: RecordingFormat) {
        presentation.complete()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            ShortcutsManager.shared.recordingFormat = format
            OverlayManager.shared.showSelectionOverlay()
        }
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct OnboardingCard<Content: View>: View {
    let number: Int
    let icon: String
    let title: String
    let description: String
    let palette: StudioPalette
    @ViewBuilder var content: () -> Content
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Text("\(number)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                    .frame(width: 21, height: 21)
                    .background(
                        Circle()
                            .fill(palette.accentSoft)
                            .overlay(Circle().strokeBorder(palette.accent.opacity(0.25), lineWidth: 0.5))
                    )
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                Spacer(minLength: 0)
            }

            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(description)
                .font(.system(size: 10.5))
                .foregroundStyle(palette.textSecondary)
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 2)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .frame(maxWidth: .infinity, minHeight: 194, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(palette.surface.opacity(palette.isDark ? 0.38 : 0.62))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            isHovered ? palette.accent.opacity(0.38) : palette.hairline,
                            lineWidth: isHovered ? 1 : 0.75
                        )
                )
                .shadow(color: palette.previewShadow.opacity(isHovered ? 0.42 : 0.22), radius: isHovered ? 10 : 6, y: 4)
        )
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.16), value: isHovered)
        .accessibilityElement(children: .contain)
    }
}

private struct OnboardingKeyRow: View {
    let title: String
    let keys: String
    let palette: StudioPalette

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
            Text(keys)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.textSecondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1.5)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(palette.segmentBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(palette.hairline, lineWidth: 0.5)
                        )
                )
        }
    }
}

private struct OnboardingActionRow: View {
    let title: String
    let keys: String
    let systemImage: String
    let palette: StudioPalette
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.accent)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(keys)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(palette.segmentBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(palette.hairline, lineWidth: 0.5)
                            )
                    )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? palette.hoverBackground : palette.surface.opacity(palette.isDark ? 0.5 : 0.7))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(isHovered ? palette.accent.opacity(0.35) : palette.hairline, lineWidth: 0.75)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}

private struct OnboardingPermissionRow: View {
    let title: String
    let granted: Bool
    let palette: StudioPalette
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(granted ? palette.emerald : palette.coral)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(granted ? "Granted".localized : "Needs Permission".localized)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(granted ? palette.emerald : palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Button(action: action) {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isHovered ? palette.accent : palette.textSecondary)
                    .frame(width: 20, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isHovered ? palette.accentSoft : palette.segmentBackground)
                    )
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Open Settings".localized)
            .accessibilityLabel("Open Settings".localized)
            .onHover { isHovered = $0 }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.surface.opacity(palette.isDark ? 0.45 : 0.68))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 0.75)
                )
        )
    }
}
