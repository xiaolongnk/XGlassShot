import SwiftUI
import AppKit
import KeyboardShortcuts

struct ContentView: View {
    @ObservedObject private var storage = StorageManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var settings = SettingsPresentation.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @StateObject private var toast = ToastPresenter()
    @State private var showSidebar = false

    var body: some View {
        ZStack {
            GlassSurface()
            VStack(spacing: 0) {
                TopBarView(showSidebar: $showSidebar, toast: toast)
                CapturePreviewView(
                    storageManager: storage,
                    toast: toast,
                    showSidebar: $showSidebar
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
        .animation(.easeOut(duration: 0.2), value: toast.item)
        .background(CompactWindowSizing())
        .ignoresSafeArea()
        .preferredColorScheme(appearance.preferredColorScheme)
        .sheet(isPresented: $settings.isPresented) {
            SettingsDock(storageManager: storage, shortcutsManager: ShortcutsManager.shared)
        }
        .onAppear {
            PlaybackControlsGuard.shared.update(
                settingsPresented: settings.isPresented,
                preferencesPresented: false
            )
        }
        .onChange(of: settings.isPresented) { _, presented in
            PlaybackControlsGuard.shared.update(
                settingsPresented: presented,
                preferencesPresented: false
            )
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
