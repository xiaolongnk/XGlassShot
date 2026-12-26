import SwiftUI
import AppKit

@available(macOS 12.3, *)
struct GIFExportView: View {
    let sourceURL: URL
    var onExported: ((URL) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var appearance = AppAppearance.shared
    @ObservedObject private var localization = LocalizationManager.shared

    @State private var options = GIFExporter.Options.loadFromDefaults()
    @State private var duration: TimeInterval = 0
    @State private var naturalSize: CGSize = .zero
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 0
    @State private var isLoadingMetadata = true
    @State private var metadataError: String?

    @State private var isExporting = false
    @State private var progress: Double = 0
    @State private var exportTask: Task<Void, Never>?
    @State private var exportResult: GIFExporter.ExportResult?
    @State private var exportError: String?
    @State private var copied = false

    private var trimmedDuration: TimeInterval {
        max(0.1, trimEnd - trimStart)
    }

    private var estimatedSizeText: String {
        let bytes = GIFExporter.estimateByteSize(
            duration: trimmedDuration,
            naturalSize: naturalSize,
            options: effectiveOptions
        )
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private var effectiveOptions: GIFExporter.Options {
        var opts = options
        if duration > 0.2 {
            opts.trimStart = trimStart
            opts.trimEnd = trimEnd
        }
        return opts
    }

    var body: some View {
        let theme = appearance.theme
        VStack(spacing: 0) {
            header(theme: theme)
            Divider().opacity(0.25)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if isLoadingMetadata {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Loading video…".localized)
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                    } else if let metadataError {
                        Text(metadataError)
                            .font(.system(size: 12))
                            .foregroundStyle(.red)
                    } else {
                        presetControls(theme: theme)
                        trimControls(theme: theme)
                        frameAndEstimateSection(theme: theme)
                    }

                    if isExporting {
                        exportProgressSection(theme: theme)
                    } else if let exportResult {
                        exportSuccessSection(exportResult, theme: theme)
                    } else if let exportError {
                        Text(exportError)
                            .font(.system(size: 12))
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }

            Divider().opacity(0.25)
            footer(theme: theme)
        }
        .frame(width: 440, height: 520)
        .background(GlassSurface())
        .preferredColorScheme(appearance.preferredColorScheme)
        .onExitCommand {
            exportTask?.cancel()
            dismiss()
        }
        .onDisappear {
            exportTask?.cancel()
            options.saveToDefaults()
        }
        .task {
            await loadMetadata()
        }
    }

    private func header(theme: GlassTheme) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Export GIF".localized)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Text(sourceURL.lastPathComponent)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button {
                exportTask?.cancel()
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(theme.textSecondary.opacity(0.55))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func presetControls(theme: GlassTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            labeledRow(title: "Frame Rate".localized, theme: theme) {
                Picker("Frame Rate".localized, selection: $options.fps) {
                    ForEach(GIFExporter.FPS.allCases) { fps in
                        Text(fps.title).tag(fps)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            labeledRow(title: "Max Width".localized, theme: theme) {
                Picker("Max Width".localized, selection: $options.maxWidth) {
                    ForEach(GIFExporter.MaxWidth.allCases) { width in
                        Text(width.title).tag(width)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            labeledRow(title: "Loop".localized, theme: theme) {
                Picker("Loop".localized, selection: $options.loopMode) {
                    Text("Infinite".localized).tag(GIFExporter.LoopMode.infinite)
                    Text("Play Once".localized).tag(GIFExporter.LoopMode.once)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
        .disabled(isExporting)
    }

    @ViewBuilder
    private func trimControls(theme: GlassTheme) -> some View {
        if duration > 0.2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Trim Range".localized)
                        .font(.system(size: 11, weight: .semibold))
                        .textCase(.uppercase)
                        .foregroundStyle(theme.textSecondary)
                    Spacer()
                    Text("\(formatSeconds(trimStart)) – \(formatSeconds(trimEnd)) (\(formatSeconds(trimmedDuration)))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.textSecondary)
                }

                HStack(spacing: 10) {
                    Text("Start".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 42, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { trimStart },
                            set: { trimStart = min($0, max(0, trimEnd - 0.2)) }
                        ),
                        in: 0...max(0.2, duration)
                    )
                }

                HStack(spacing: 10) {
                    Text("End".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 42, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { trimEnd },
                            set: { trimEnd = max($0, min(duration, trimStart + 0.2)) }
                        ),
                        in: 0...max(0.2, duration)
                    )
                }
            }
            .disabled(isExporting)
        }
    }

    private func frameAndEstimateSection(theme: GlassTheme) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $options.includeLiquidGlassFrame) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Liquid Glass Frame".localized)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.textPrimary)
                    Text("Rounded corners, soft shadow & gradient backdrop".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textSecondary)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(isExporting)

            HStack {
                Text("Estimated Size".localized)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                Text("~\(estimatedSizeText) · \(formatSeconds(trimmedDuration))")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.glass)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(theme.glassBorder, lineWidth: 1)
                    )
            )
        }
    }

    private func exportProgressSection(theme: GlassTheme) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Exporting GIF…".localized)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textPrimary)
                Spacer()
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.textSecondary)
            }
            ProgressView(value: progress)
                .progressViewStyle(.linear)
        }
    }

    private func exportSuccessSection(_ result: GIFExporter.ExportResult, theme: GlassTheme) -> some View {
        let sizeString = ByteCountFormatter.string(fromByteCount: result.byteSize, countStyle: .file)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("GIF Exported".localized)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Spacer()
                Text("\(sizeString) · \(result.frameCount)f")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.textSecondary)
            }

            HStack(spacing: 10) {
                Button {
                    if ClipboardRegisterManager.shared.copyImage(at: result.url) {
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                    }
                } label: {
                    Label(
                        copied ? "Copied!".localized : "Copy GIF".localized,
                        systemImage: copied ? "checkmark.circle.fill" : "doc.on.clipboard"
                    )
                }
                .modifier(CaptureActionStyle(prominent: true))

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([result.url])
                } label: {
                    Label("Reveal in Finder".localized, systemImage: "folder")
                }
                .modifier(CaptureActionStyle(prominent: false))
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(theme.glass)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(theme.glassBorder, lineWidth: 1)
                )
        )
    }

    private func footer(theme: GlassTheme) -> some View {
        HStack {
            if isExporting {
                Button("Cancel".localized) {
                    exportTask?.cancel()
                    isExporting = false
                }
                .modifier(CaptureActionStyle(prominent: false))
            } else {
                Button("Done".localized) {
                    dismiss()
                }
                .modifier(CaptureActionStyle(prominent: false))
            }

            Spacer()

            if !isExporting {
                Button {
                    startExport()
                } label: {
                    Label(exportResult == nil ? "Export GIF".localized : "Export Again".localized,
                          systemImage: "sparkles.rectangle.stack")
                }
                .modifier(CaptureActionStyle(prominent: true))
                .disabled(isLoadingMetadata || metadataError != nil)
            }
        }
        .padding(16)
    }

    private func labeledRow<Content: View>(title: String, theme: GlassTheme, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(theme.textSecondary)
            content()
        }
    }

    private func formatSeconds(_ seconds: TimeInterval) -> String {
        String(format: "%.1fs", max(0, seconds))
    }

    private func loadMetadata() async {
        isLoadingMetadata = true
        metadataError = nil
        do {
            let meta = try await GIFExporter.inspectVideo(at: sourceURL)
            duration = meta.duration
            naturalSize = meta.naturalSize
            trimStart = 0
            trimEnd = meta.duration
            isLoadingMetadata = false
        } catch {
            metadataError = error.localizedDescription
            isLoadingMetadata = false
        }
    }

    private func startExport() {
        options.saveToDefaults()
        isExporting = true
        progress = 0
        exportError = nil
        exportResult = nil
        let exportOpts = effectiveOptions
        let prefix = ShortcutsManager.shared.currentPrefix

        exportTask = Task {
            let stagedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("glasscap-export-\(UUID().uuidString).gif")
            defer { try? FileManager.default.removeItem(at: stagedURL) }
            do {
                let stagedResult = try await GIFExporter.export(
                    from: sourceURL,
                    to: stagedURL,
                    options: exportOpts
                ) { value in
                    Task { @MainActor in
                        self.progress = value
                    }
                }
                let savedURL = try await StorageManager.shared.saveGIF(from: stagedURL, prefix: prefix)
                let finalResult = GIFExporter.ExportResult(
                    url: savedURL,
                    frameCount: stagedResult.frameCount,
                    deduplicatedCount: stagedResult.deduplicatedCount,
                    duration: stagedResult.duration,
                    pixelSize: stagedResult.pixelSize,
                    byteSize: stagedResult.byteSize
                )
                self.exportResult = finalResult
                self.isExporting = false
                onExported?(savedURL)
            } catch is CancellationError {
                self.isExporting = false
            } catch StorageError.saveCancelled {
                self.isExporting = false
            } catch {
                self.exportError = error.localizedDescription
                self.isExporting = false
            }
        }
    }
}
