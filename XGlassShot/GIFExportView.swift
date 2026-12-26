import SwiftUI
import AppKit

@available(macOS 12.3, *)
struct GIFExportView: View {
    let sourceURL: URL
    var onExported: ((URL) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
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
        let palette = StudioPalette(colorScheme: colorScheme)
        VStack(spacing: 0) {
            header(palette: palette)
            Rectangle().fill(palette.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoadingMetadata {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Loading video…".localized)
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 28)
                    } else if let metadataError {
                        Text(metadataError)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.coral)
                    } else {
                        VStack(spacing: 0) {
                            inlineRow(title: "Frame Rate".localized, palette: palette) {
                                Picker("Frame Rate".localized, selection: $options.fps) {
                                    ForEach(GIFExporter.FPS.allCases) { fps in
                                        Text(fps.title).tag(fps)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 190)
                            }
                            Divider()
                            inlineRow(title: "Max Width".localized, palette: palette) {
                                Picker("Max Width".localized, selection: $options.maxWidth) {
                                    ForEach(GIFExporter.MaxWidth.allCases) { width in
                                        Text(width.title).tag(width)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 190)
                            }
                            Divider()
                            inlineRow(title: "Loop".localized, palette: palette) {
                                Picker("Loop".localized, selection: $options.loopMode) {
                                    Text("Infinite".localized).tag(GIFExporter.LoopMode.infinite)
                                    Text("Play Once".localized).tag(GIFExporter.LoopMode.once)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 190)
                            }
                            Divider()
                            Toggle(isOn: $options.includeLiquidGlassFrame) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Liquid Glass Frame".localized)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(palette.textPrimary)
                                    Text("Rounded corners, soft shadow & gradient backdrop".localized)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(palette.textTertiary)
                                }
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .padding(.vertical, 10)
                        }
                        .padding(.horizontal, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(palette.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(palette.hairline, lineWidth: 1)
                                )
                        )
                        .disabled(isExporting)

                        trimControls(palette: palette)
                    }

                    if isExporting {
                        exportProgressSection(palette: palette)
                    } else if let exportResult {
                        exportSuccessSection(exportResult, palette: palette)
                    } else if let exportError {
                        Text(exportError)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.coral)
                    }
                }
                .padding(16)
            }

            Rectangle().fill(palette.hairline).frame(height: 1)
            footer(palette: palette)
        }
        .frame(width: 420, height: 470)
        .background(palette.windowBackground)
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

    private func header(palette: StudioPalette) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Export GIF".localized)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text(sourceURL.lastPathComponent)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if !isLoadingMetadata && metadataError == nil {
                Text("~\(estimatedSizeText) · \(formatSeconds(trimmedDuration))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(palette.accentSoft))
            }

            Button {
                exportTask?.cancel()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(palette.segmentBackground))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func inlineRow<Content: View>(
        title: String,
        palette: StudioPalette,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textSecondary)
            Spacer()
            content()
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func trimControls(palette: StudioPalette) -> some View {
        if duration > 0.2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Trim Range".localized)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text("\(formatSeconds(trimStart)) – \(formatSeconds(trimEnd))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                }

                HStack(spacing: 10) {
                    Text("Start".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 40, alignment: .leading)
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
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 40, alignment: .leading)
                    Slider(
                        value: Binding(
                            get: { trimEnd },
                            set: { trimEnd = max($0, min(duration, trimStart + 0.2)) }
                        ),
                        in: 0...max(0.2, duration)
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(palette.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(palette.hairline, lineWidth: 1)
                    )
            )
            .disabled(isExporting)
        }
    }

    private func exportProgressSection(palette: StudioPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Exporting GIF…".localized)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
            }
            ProgressView(value: progress)
                .progressViewStyle(.linear)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 1)
                )
        )
    }

    private func exportSuccessSection(_ result: GIFExporter.ExportResult, palette: StudioPalette) -> some View {
        let sizeString = ByteCountFormatter.string(fromByteCount: result.byteSize, countStyle: .file)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(palette.emerald)
                Text("GIF Exported".localized)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("\(sizeString) · \(result.frameCount)f")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
            }

            HStack(spacing: 8) {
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
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 1)
                )
        )
    }

    private func footer(palette: StudioPalette) -> some View {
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
                          systemImage: "square.and.arrow.down")
                }
                .modifier(CaptureActionStyle(prominent: true))
                .disabled(isLoadingMetadata || metadataError != nil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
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
