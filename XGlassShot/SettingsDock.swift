import SwiftUI

struct SettingsDock: View {
    @ObservedObject var storageManager: StorageManager
    @ObservedObject var shortcutsManager: ShortcutsManager
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var presentation = SettingsPresentation.shared
    @ObservedObject private var launch = LaunchManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var clipboardStore = ClipboardHistoryStore.shared
    @AppStorage(GlassCapPreferences.clickHistoryToCopyKey) private var clickHistoryToCopy = true
    @AppStorage(GlassCapPreferences.hideCursorWhileRecordingKey) private var hideCursorWhileRecording = GlassCapPreferences.defaultHideCursorWhileRecording
    @AppStorage(GlassCapPreferences.recordSystemAudioKey) private var recordSystemAudio = GlassCapPreferences.defaultRecordSystemAudio
    @AppStorage(GlassCapPreferences.recordMicrophoneKey) private var recordMicrophone = GlassCapPreferences.defaultRecordMicrophone
    @AppStorage(GlassCapPreferences.micNoiseSuppressionKey) private var micNoiseSuppression = GlassCapPreferences.defaultMicNoiseSuppression
    @AppStorage(GlassCapPreferences.recordingFrameRateKey) private var recordingFrameRate = GlassCapPreferences.defaultRecordingFrameRate
    @AppStorage(GlassCapPreferences.cleanStudioBackdropKey) private var cleanStudioBackdrop = GlassCapPreferences.defaultCleanStudioBackdrop
    @AppStorage(GlassCapPreferences.studioBackdropPresetKey) private var studioBackdropPreset = GlassCapPreferences.defaultStudioBackdrop.rawValue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @FocusState private var isPrefixFocused: Bool
    @State private var isChoosingDirectory = false

    var body: some View {
        let palette = StudioPalette(colorScheme: colorScheme, theme: appearance.theme)
        VStack(spacing: 14) {
            Text("Settings".localized)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            tabBar(palette: palette)

            ScrollView {
                VStack(spacing: 0) {
                    switch presentation.tab {
                    case .general: generalSettings(palette: palette)
                    case .appearance: appearanceSettings(palette: palette)
                    case .capture: captureSettings(palette: palette)
                    case .saving: savingSettings(palette: palette)
                    case .shortcuts: KeyboardShortcutsView(shortcutsManager: shortcutsManager)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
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
                    .tint(palette.accent)
            }
        }
        .padding(20)
        .frame(minWidth: 560, idealWidth: 600, minHeight: 460, idealHeight: 520)
        .tint(palette.accent)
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

    private func generalSettings(palette: StudioPalette) -> some View {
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
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(palette.accent)
            }
            Divider()
            SettingsRow("Click history item to copy immediately".localized) {
                Toggle("Click history item to copy immediately".localized, isOn: $clickHistoryToCopy)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(palette.accent)
            }
            Divider()
            SettingsRow("Text clipboard limit".localized) {
                HStack(spacing: 8) {
                    Picker("Text clipboard limit".localized, selection: Binding(
                        get: { clipboardStore.maxItems },
                        set: { clipboardStore.setMaxItems($0) }
                    )) {
                        ForEach(GlassCapPreferences.supportedTextClipboardLimits, id: \.self) { limit in
                            Text("\(limit)").tag(limit)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 80)

                    Button("Clear All".localized) {
                        clipboardStore.clearAll()
                    }
                    .controlSize(.small)
                    .disabled(clipboardStore.entries.isEmpty)
                }
            }
            Divider()
            SettingsRow("Shortcuts".localized) {
                HStack(spacing: 8) {
                    shortcutBadge(title: "Screenshot".localized, keys: AppShortcut.captureScreenshot.shortcutText, palette: palette)
                    shortcutBadge(title: "MOV", keys: AppShortcut.captureZone.shortcutText, palette: palette)
                    shortcutBadge(title: "GIF", keys: AppShortcut.captureGIF.shortcutText, palette: palette)
                    Button("Edit".localized) {
                        presentation.tab = .shortcuts
                    }
                    .controlSize(.small)
                }
            }
            Divider()
            SettingsRow("Onboarding".localized) {
                Button("Replay Onboarding".localized) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        OnboardingPresentation.shared.show()
                    }
                }
                .controlSize(.small)
            }
            Divider()
            SettingsRow("LumiCat") {
                Text((Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")")
                    .foregroundStyle(.secondary)
                    .help(Bundle.main.infoDictionary?["GlassCapSourceRevision"] as? String ?? "")
            }
        }
    }

    private func shortcutBadge(title: String, keys: String, palette: StudioPalette) -> some View {
        HStack(spacing: 3) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Text(keys)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2.5)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(palette.segmentBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 0.5)
                )
        )
        .fixedSize()
    }

    private func appearanceSettings(palette: StudioPalette) -> some View {
        Group {
            SettingsRow("Appearance".localized) {
                Picker("Appearance".localized, selection: $appearance.mode) {
                    ForEach(AppAppearance.Mode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .tint(palette.accent)
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("Theme".localized)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                GlassThemeSwatchPicker()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 12)
            Divider()
            SettingsRow("Transparency".localized) {
                HStack(spacing: 10) {
                    Slider(value: $appearance.transparency, in: 0...1.0, step: 0.05)
                        .tint(palette.accent)
                        .accessibilityLabel("Transparency".localized)
                    Text(appearance.transparency, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 12, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                        .frame(width: 44, alignment: .trailing)
                }
                .disabled(reduceTransparency)
                .help("Only the glass background changes; captures stay clear.".localized)
            }
            if reduceTransparency {
                Text("Reduce Transparency is enabled in macOS.".localized)
                    .font(.system(size: 10))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
            } else {
                Text("Only the glass background changes; captures stay clear.".localized)
                    .font(.system(size: 10))
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 10)
            }
        }
    }

    private func captureSettings(palette: StudioPalette) -> some View {
        Group {
            SettingsRow("Image quality".localized) {
                Picker("Image quality".localized, selection: $shortcutsManager.captureQuality) {
                    ForEach(CaptureQuality.allCases, id: \.self) { quality in
                        Text(quality.title).tag(quality)
                    }
                }.labelsHidden()
            }
            Text(AppShortcut.toggleQuality.hint)
                .font(.caption).foregroundStyle(palette.textSecondary)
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
                .tint(palette.accent)
            }
            Divider()
            SettingsRow("Frame Rate".localized) {
                Picker("Frame Rate".localized, selection: Binding(
                    get: { GlassCapPreferences.normalizedRecordingFrameRate(recordingFrameRate) },
                    set: { recordingFrameRate = GlassCapPreferences.normalizedRecordingFrameRate($0) }
                )) {
                    ForEach(GlassCapPreferences.supportedRecordingFrameRates, id: \.self) { rate in
                        Text("\(rate) fps").tag(rate)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
                .tint(palette.accent)
            }
            Divider()
            SettingsRow("Hide cursor while recording".localized) {
                Toggle("Hide cursor while recording".localized, isOn: $hideCursorWhileRecording)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
            }
            Divider()
            SettingsRow("Clean Window + Studio Backdrop".localized) {
                Toggle("Clean Window + Studio Backdrop".localized, isOn: $cleanStudioBackdrop)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
                    .help("Composite recordings over a clean studio backdrop with rounded corners and a soft shadow.".localized)
            }
            if cleanStudioBackdrop {
                SettingsRow("Studio Backdrop".localized) {
                    Picker("Studio Backdrop".localized, selection: $studioBackdropPreset) {
                        ForEach(GlassCapPreferences.studioBackdropPresets, id: \.self) { preset in
                            Text(preset.title).tag(preset.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .tint(palette.accent)
                }
            }
            Divider()
            SettingsRow("Record system audio".localized) {
                Toggle("Record system audio".localized, isOn: $recordSystemAudio)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
            }
            Divider()
            SettingsRow("Record microphone".localized) {
                Toggle("Record microphone".localized, isOn: $recordMicrophone)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
            }
            Divider()
            SettingsRow("Mic noise suppression".localized) {
                Toggle("Mic noise suppression".localized, isOn: $micNoiseSuppression)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
                    .help("Voice processing, echo cancellation & 80 Hz rumble filter".localized)
            }
            Text("Voice processing, echo cancellation & 80 Hz rumble filter".localized)
                .font(.caption).foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
            Divider()
            SettingsRow("Capture sound".localized) {
                Toggle("Capture sound".localized, isOn: $storageManager.playCaptureSound)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
            }
            Divider()
            SettingsRow("Image border".localized) {
                Toggle("Image border".localized, isOn: $storageManager.addScreenshotOutline)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
            }
        }
    }

    private func savingSettings(palette: StudioPalette) -> some View {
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
                    .font(.system(size: 10)).foregroundStyle(palette.textSecondary)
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
            Text((CaptureFileStore.sanitizedPrefix(shortcutsManager.currentPrefix).isEmpty ? CaptureFileStore.defaultFilenameTag : CaptureFileStore.sanitizedPrefix(shortcutsManager.currentPrefix)) + "_MMDD_HHmmss.png")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading).lineLimit(2).padding(.bottom, 10)
            Divider()
            SettingsRow("Ask where to save".localized) {
                Toggle("Ask where to save".localized, isOn: $storageManager.alwaysAskWhereToSave)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small).tint(palette.accent)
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
