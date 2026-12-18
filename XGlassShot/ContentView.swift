import SwiftUI
import AppKit
import KeyboardShortcuts

struct ContentView: View {
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var settings = SettingsPresentation.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @StateObject private var toast = ToastPresenter()
    @State private var showPreferences = false

    var body: some View {
        let theme = appearance.theme
        ZStack {
            GlassSurface()
            VStack(spacing: 0) {
                TopBarView(showPreferences: $showPreferences, toast: toast)
                CapturePreviewView(storageManager: storage, toast: toast, showPreferences: $showPreferences)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if showPreferences {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.16)) { showPreferences = false }
                    }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if showPreferences {
                PreferencesPopover(isPresented: $showPreferences,
                                   storage: storage,
                                   shortcuts: ShortcutsManager.shared)
                    .padding(.trailing, 22)
                    .padding(.bottom, 66)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        .overlay(alignment: .top) {
            if let item = toast.item {
                ToastBanner(item: item)
                    .padding(.top, 66)
                    .transition(.opacity.combined(with: .offset(y: -8)))
                    .id(item.id)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast.item)
        .animation(.easeOut(duration: 0.16), value: showPreferences)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(WindowRimOverlay(theme: theme))
        .background(CompactWindowSizing())
        .ignoresSafeArea()
        .preferredColorScheme(appearance.preferredColorScheme)
        .sheet(isPresented: $settings.isPresented) {
            SettingsDock(storageManager: storage, shortcutsManager: ShortcutsManager.shared)
        }
        .onAppear {
            PlaybackControlsGuard.shared.update(
                settingsPresented: settings.isPresented,
                preferencesPresented: showPreferences
            )
        }
        .onChange(of: settings.isPresented) { _, presented in
            PlaybackControlsGuard.shared.update(
                settingsPresented: presented,
                preferencesPresented: showPreferences
            )
        }
        .onChange(of: showPreferences) { _, presented in
            PlaybackControlsGuard.shared.update(
                settingsPresented: settings.isPresented,
                preferencesPresented: presented
            )
        }
    }
}

private struct WindowRimOverlay: View {
    let theme: GlassTheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(theme.winOuter, lineWidth: 1)
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(stops: [
                        .init(color: theme.winRim, location: 0),
                        .init(color: theme.winRim.opacity(0.35), location: 0.35),
                        .init(color: theme.winRim.opacity(0), location: 0.75)
                    ], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1.5
                )
        }
        .allowsHitTesting(false)
    }
}

struct CaptureMenuCommands: Commands {
    @ObservedObject private var overlay = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    var body: some Commands {
        CommandMenu("Capture".localized) {
            Button("Screenshot".localized) { overlay.showScreenshotOverlay() }
                .globalKeyboardShortcut(AppShortcut.captureScreenshot.name).disabled(overlay.isBusy)
            Button(overlay.isRecording ? "Stop Recording".localized : "Record".localized) {
                if overlay.isRecording { Task { await overlay.stopRecording() } }
                else { overlay.showSelectionOverlay() }
            }
            .globalKeyboardShortcut(AppShortcut.captureZone.name)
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
