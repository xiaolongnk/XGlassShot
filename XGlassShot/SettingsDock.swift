import SwiftUI

struct SettingsDock: View {
    @ObservedObject var storageManager: StorageManager
    @ObservedObject var shortcutsManager: ShortcutsManager
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var presentation = SettingsPresentation.shared
    @ObservedObject private var launch = LaunchManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var isPrefixFocused: Bool
    @State private var isChoosingDirectory = false

    var body: some View {
        let palette = StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
        VStack(spacing: 12) {
            Text("Settings".localized)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            tabBar(palette: palette)

            ScrollView {
                VStack(spacing: 0) {
                    switch presentation.tab {
                    case .general: generalSettings
                    case .appearance: appearanceSettings
                    case .capture: captureSettings
                    case .saving: savingSettings
                    case .shortcuts: KeyboardShortcutsView(shortcutsManager: shortcutsManager)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 14)
            }
            .scrollContentBackground(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: 1)
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack {
                Text("Settings save automatically".localized)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textTertiary)
                Spacer()
                Button("Done".localized) { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .modifier(CaptureActionStyle(prominent: true))
            }
        }
        .padding(16)
        .frame(width: 470, height: 400)
        .background(palette.windowBackground)
        .preferredColorScheme(appearance.preferredColorScheme)
        .onChange(of: presentation.savingFocusRequest) { _, _ in
            isPrefixFocused = false
            focusPrefix()
        }
        .onExitCommand { dismiss() }
    }

    private func tabBar(palette: StudioPalette) -> some View {
        HStack(spacing: 2) {
            ForEach(SettingsPresentation.Tab.allCases, id: \.self) { tab in
                let selected = presentation.tab == tab
                Button {
                    presentation.tab = tab
                } label: {
                    Text(tabTitle(tab).localized)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? palette.textPrimary : palette.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(palette.segmentActive)
                                    .shadow(color: palette.segmentShadow, radius: 1.5, y: 1)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                            .strokeBorder(palette.hairline, lineWidth: 0.5)
                                    )
                            }
                        }
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel(tabTitle(tab).localized)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(palette.segmentBackground)
        )
    }

    private func tabTitle(_ tab: SettingsPresentation.Tab) -> String {
        switch tab {
        case .general: return "General"
        case .appearance: return "Appearance"
        case .capture: return "Capture"
        case .saving: return "Saving"
        case .shortcuts: return "Shortcuts"
        }
    }

    private var generalSettings: some View {
        Group {
            SettingsRow("Language".localized) {
                Picker("Language".localized, selection: $localization.currentLanguage) {
                    ForEach(AppLanguage.allCases) { language in Text(language.displayName).tag(language) }
                }.labelsHidden()
            }
            Divider()
            SettingsRow("Launch at login".localized) {
                Toggle("Launch at login".localized, isOn: Binding(
                    get: { launch.isAutoStartEnabled },
                    set: { if $0 { launch.register() } else { launch.unregister() } }
                )).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            Divider()
            SettingsRow("XGlassShot") {
                Text((Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")")
                    .foregroundStyle(.secondary)
                    .help(Bundle.main.infoDictionary?["GlassCapSourceRevision"] as? String ?? "")
            }
        }
    }

    private var appearanceSettings: some View {
        Group {
            SettingsRow("Appearance".localized) {
                Picker("Appearance".localized, selection: $appearance.mode) {
                    ForEach(AppAppearance.Mode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
            Divider()
            SettingsRow("Theme".localized) {
                GlassThemeSwatchPicker()
            }
            Divider()
            SettingsRow("Transparency".localized) {
                HStack(spacing: 8) {
                    Slider(value: $appearance.transparency, in: 0...0.8, step: 0.05)
                        .accessibilityLabel("Transparency".localized)
                    Text(appearance.transparency, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().frame(width: 32, alignment: .trailing)
                }
                .disabled(reduceTransparency)
                .help("Only the glass background changes; captures stay clear.".localized)
            }
            if reduceTransparency {
                Text("Reduce Transparency is enabled in macOS.".localized)
                    .font(.system(size: 10)).foregroundStyle(.secondary).padding(.bottom, 8)
            } else {
                Text("Only the glass background changes; captures stay clear.".localized)
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
            }
        }
    }

    private var captureSettings: some View {
        Group {
            SettingsRow("Image quality".localized) {
                Picker("Image quality".localized, selection: $shortcutsManager.captureQuality) {
                    ForEach(CaptureQuality.allCases, id: \.self) { quality in
                        Text(quality.title).tag(quality)
                    }
                }.labelsHidden()
            }
            Text(AppShortcut.toggleQuality.hint)
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
            Divider()
            SettingsRow("Record Format".localized) {
                Picker("Record Format".localized, selection: $shortcutsManager.recordingFormat) {
                    ForEach(RecordingFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Divider()
            SettingsRow("Capture sound".localized) {
                Toggle("Capture sound".localized, isOn: $storageManager.playCaptureSound)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
            Divider()
            SettingsRow("Image border".localized) {
                Toggle("Image border".localized, isOn: $storageManager.addScreenshotOutline)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
    }

    private var savingSettings: some View {
        Group {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Folder".localized).fontWeight(.medium)
                    Spacer()
                    Button("Choose…".localized) {
                        let window = NSApp.keyWindow
                        Task {
                            isChoosingDirectory = true
                            _ = await storageManager.selectSaveDirectory(presenting: window)
                            isChoosingDirectory = false
                            focusPrefix()
                        }
                    }
                    .disabled(isChoosingDirectory)
                }
                Text(storageManager.defaultSaveDirectory.path)
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                    .textSelection(.enabled).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }.padding(.vertical, 12)
            Divider()
            SettingsRow("Filename prefix".localized) {
                TextField("Filename prefix".localized, text: $shortcutsManager.currentPrefix)
                    .textFieldStyle(.roundedBorder).labelsHidden()
                    .focused($isPrefixFocused)
                    .onAppear { focusPrefix() }
                    .onSubmit { dismiss() }
            }
            Text((CaptureFileStore.sanitizedPrefix(shortcutsManager.currentPrefix).isEmpty ? "" : CaptureFileStore.sanitizedPrefix(shortcutsManager.currentPrefix) + "_") + "YYYYMMDD-HHmmss-SSS-id.png")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).lineLimit(2).padding(.bottom, 10)
            Divider()
            SettingsRow("Ask where to save".localized) {
                Toggle("Ask where to save".localized, isOn: $storageManager.alwaysAskWhereToSave)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
        .font(.system(size: 12))
    }

    private func focusPrefix() {
        DispatchQueue.main.async {
            guard presentation.isPresented, presentation.tab == .saving else { return }
            isPrefixFocused = true
        }
    }
}

private struct SettingsRow<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }
    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 112, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 12))
        .padding(.vertical, 10)
    }
}
