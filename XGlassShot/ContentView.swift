import SwiftUI
import AppKit
import KeyboardShortcuts
import OntideLicenseKit

struct ContentView: View {
    @Environment(LicenseManager.self) private var licenseManager
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var settings = SettingsPresentation.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var onboarding = OnboardingPresentation.shared
    @StateObject private var toast = ToastPresenter()
    @AppStorage(GlassCapPreferences.showHistorySidebarKey)
    private var storedShowSidebar = GlassCapPreferences.defaultShowHistorySidebar
    @AppStorage(GlassCapPreferences.showClipboardSidebarKey)
    private var storedShowTextRail = GlassCapPreferences.defaultShowClipboardSidebar
    @State private var forceAuditRails = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var showSidebar: Binding<Bool> {
        Binding(
            get: { forceAuditRails || storedShowSidebar },
            set: { if !forceAuditRails { storedShowSidebar = $0 } }
        )
    }

    private var showTextRail: Binding<Bool> {
        Binding(
            get: { forceAuditRails || storedShowTextRail },
            set: { if !forceAuditRails { storedShowTextRail = $0 } }
        )
    }

    var body: some View {
        ZStack {
            GlassSurface()
            VStack(spacing: 0) {
                TopBarView(showSidebar: showSidebar, showTextRail: showTextRail, toast: toast)
                CapturePreviewView(
                    storageManager: storage,
                    toast: toast,
                    showSidebar: showSidebar,
                    showTextRail: showTextRail
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .top) {
            if let item = toast.item {
                ToastBanner(item: item)
                    .padding(.top, 64)
                    .transition(.opacity.combined(with: .offset(y: -8)))
                    .id(item.id)
            }
        }
        .overlay {
            if !reduceTransparency {
                let palette = StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(palette.glassTopSpecularGradient, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast.item)
        .background(CompactWindowSizing())
        .ignoresSafeArea()
        .preferredColorScheme(appearance.preferredColorScheme)
        .sheet(isPresented: $settings.isPresented) {
            SettingsDock(storageManager: storage, shortcutsManager: ShortcutsManager.shared)
        }
        .sheet(isPresented: $onboarding.isPresented) {
            GlassCapOnboardingView()
        }
        .onAppear {
            PlaybackControlsGuard.shared.update(
                settingsPresented: settings.isPresented,
                preferencesPresented: false
            )
            let env = ProcessInfo.processInfo.environment
            if env["GLASSCAP_AUDIT_RAILS"] == "1" {
                if env["GLASSCAP_AUDIT_ANNOTATE"] == "1" {
                    // Keep rails mutable so Annotation Focus Mode genuinely collapses them in audit captures.
                    storedShowSidebar = true
                    storedShowTextRail = true
                } else {
                    forceAuditRails = true
                }
            }
            if let tab = ProcessInfo.processInfo.environment["GLASSCAP_AUDIT_SETTINGS"] {
                let requested = SettingsPresentation.Tab(rawValue: tab) ?? .general
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    SettingsPresentation.shared.show(requested)
                }
            }
            if env["GLASSCAP_AUDIT_RAILS"] != "1" && env["GLASSCAP_AUDIT_ANNOTATE"] != "1" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    onboarding.presentIfNeeded()
                }
            }
        }
        .onChange(of: settings.isPresented) { _, presented in
            PlaybackControlsGuard.shared.update(
                settingsPresented: presented,
                preferencesPresented: false
            )
        }
        .task {
            await licenseManager.refreshIfNeeded()
        }
    }
}

struct CaptureMenuCommands: Commands {
    @ObservedObject private var overlay = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    var body: some Commands {
        CommandMenu("Capture".localized) {
            Button("Screenshot".localized) { overlay.showScreenshotOverlay() }
                .globalKeyboardShortcut(AppShortcut.captureScreenshot.name).disabled(overlay.isBusy)
            Button(overlay.isRecording ? "Stop Recording".localized : "Record MOV".localized) {
                if overlay.isRecording { Task { await overlay.stopRecording() } }
                else {
                    ShortcutsManager.shared.recordingFormat = .mov
                    overlay.showSelectionOverlay()
                }
            }
            .globalKeyboardShortcut(AppShortcut.captureZone.name)
            .disabled(overlay.isBusy && !overlay.isRecording)
            Button(overlay.isRecording ? "Stop Recording".localized : "Record GIF".localized) {
                if overlay.isRecording { Task { await overlay.stopRecording() } }
                else {
                    ShortcutsManager.shared.recordingFormat = .gif
                    overlay.showSelectionOverlay()
                }
            }
            .globalKeyboardShortcut(AppShortcut.captureGIF.name)
            .disabled(overlay.isBusy && !overlay.isRecording)
            Divider()
            Button("Toggle quality".localized) { ShortcutsManager.shared.toggleQuality() }
                .globalKeyboardShortcut(AppShortcut.toggleQuality.name)
            Button("Filename prefix".localized) { ShortcutsManager.shared.showSaveDestinationEditor() }
                .globalKeyboardShortcut(AppShortcut.changePrefix.name)
        }
        CommandGroup(replacing: .help) {
            Button("Keyboard shortcuts".localized) { SettingsPresentation.shared.show(.shortcuts) }
                .keyboardShortcut("/", modifiers: .command)
        }
    }
}
