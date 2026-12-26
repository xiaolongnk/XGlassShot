import SwiftUI
import AppKit
import KeyboardShortcuts

/// Crystal Preferences popover anchored above the dock's ••• button.
struct PreferencesPopover: View {
    @Binding var isPresented: Bool
    @ObservedObject var storage: StorageManager
    @ObservedObject var shortcuts: ShortcutsManager
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var settings = SettingsPresentation.shared
    @ObservedObject private var localization = LocalizationManager.shared

    private var prefixDisplayName: String {
        let sanitized = CaptureFileStore.sanitizedPrefix(shortcuts.currentPrefix)
        return sanitized.isEmpty ? "Prefix".localized : sanitized
    }

    private var shortcutText: String {
        shortcuts.shortcutBindings[.captureScreenshot]?.description
            ?? AppShortcut.captureScreenshot.defaultShortcut.description
    }

    var body: some View {
        let theme = appearance.theme
        VStack(alignment: .leading, spacing: 9) {
            Text("Capture Preferences".localized)
                .font(.system(size: 11, weight: .bold))
                .textCase(.uppercase)
                .kerning(0.55)
                .foregroundStyle(theme.textSecondary)

            GlassThemeSwatchPicker()
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 2)
                .padding(.bottom, 3)

            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)

            popRow(theme: theme, title: "Save Folder".localized) {
                GlassChipButton(text: "📁 " + storage.defaultSaveDirectory.lastPathComponent,
                                help: storage.defaultSaveDirectory.path) {
                    isPresented = false
                    DispatchQueue.main.async {
                        let window = NSApp.windows.first { $0.identifier?.rawValue == "GlassCapMainWindow" }
                        Task { _ = await storage.selectSaveDirectory(presenting: window) }
                    }
                }
            }

            popRow(theme: theme, title: "Filename Prefix".localized) {
                GlassChipButton(text: "🏷 " + prefixDisplayName,
                                help: "Filename prefix".localized) {
                    isPresented = false
                    DispatchQueue.main.async { shortcuts.showSaveDestinationEditor() }
                }
            }

            popRow(theme: theme, title: "Resolution".localized) {
                Menu {
                    ForEach(CaptureQuality.allCases, id: \.self) { quality in
                        Button(quality.title) { shortcuts.captureQuality = quality }
                    }
                } label: {
                    GlassChipLabel(text: shortcuts.captureQuality.title + " ▾")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(AppShortcut.toggleQuality.hint)
            }

            popRow(theme: theme, title: "Record Format".localized) {
                Menu {
                    ForEach(RecordingFormat.allCases) { format in
                        Button(format.title) { shortcuts.recordingFormat = format }
                    }
                } label: {
                    GlassChipLabel(text: shortcuts.recordingFormat.shortTitle + " ▾")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            popRow(theme: theme, title: "Global Shortcut".localized) {
                GlassChipButton(text: shortcutText, help: "Keyboard shortcuts".localized) {
                    isPresented = false
                    DispatchQueue.main.async { settings.show(.shortcuts) }
                }
            }

            Rectangle()
                .fill(theme.divider)
                .frame(height: 1)
                .padding(.top, 1)

            PopoverFooterButton(title: "All Settings…".localized) {
                isPresented = false
                DispatchQueue.main.async { settings.show(.general) }
            }
        }
        .padding(13)
        .frame(width: 256)
        .background(
            GlassSurfaceBackground(
                shape: RoundedRectangle(cornerRadius: 18, style: .continuous),
                fill: theme.glassDock,
                border: theme.glassBorder,
                specularTop: theme.glassSpecularTop,
                specularBottom: theme.glassSpecularBottom,
                shadow1: theme.dockShadows.first,
                shadow2: theme.dockShadows.count > 1 ? theme.dockShadows[1] : nil,
                frosted: true
            )
        )
        .preferredColorScheme(appearance.preferredColorScheme)
    }

    private func popRow<Content: View>(theme: GlassTheme, title: String,
                                       @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 4)
            content()
                .frame(maxWidth: 148, alignment: .trailing)
        }
    }
}

private struct PopoverFooterButton: View {
    let title: String
    let action: () -> Void
    @State private var isHovered = false
    @FocusState private var isFocused: Bool
    @ObservedObject private var appearance = AppAppearance.shared

    var body: some View {
        let theme = appearance.theme
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isHovered ? theme.textPrimary : theme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .contentShape(Capsule())
                .background(Capsule().fill(isHovered ? theme.glassHi : Color.clear))
                .overlay(Capsule().strokeBorder(theme.textPrimary.opacity(isFocused ? 0.35 : 0), lineWidth: 1))
        }
        .buttonStyle(GlassPressButtonStyle())
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}
