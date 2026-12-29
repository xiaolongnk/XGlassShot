import SwiftUI
import AppKit
import AVFoundation

@available(macOS 12.3, *)
struct VideoStudioBar: View {
    let url: URL
    let palette: StudioPalette
    let toast: ToastPresenter

    @ObservedObject private var localization = LocalizationManager.shared

    @State private var metadata: CaptureThumbnail.VideoMetadata?
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 0
    @State private var backdrop: VideoBackdrop = .aurora
    @State private var aspect: VideoAspect = .original
    @State private var exportingPreset: VideoExportPreset?
    @State private var progress: Double = 0
    @State private var exportError: String?
    @State private var outcome: ExportOutcome?
    @State private var exportTask: Task<Void, Never>?

    struct ExportOutcome: Equatable {
        let url: URL
        let preset: VideoExportPreset
        let byteSize: Int64
        let width: Int
        let height: Int
        let duration: Double
    }

    private var duration: Double { metadata?.duration ?? 0 }
    private var trimmedDuration: Double { max(0, trimEnd - trimStart) }
    private var isExporting: Bool { exportingPreset != nil }
    private var hasValidRange: Bool { duration > 0.1 && trimEnd > trimStart + 0.05 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            trimHeader
            TrimRangeSlider(
                start: $trimStart,
                end: $trimEnd,
                duration: max(duration, 0.01),
                palette: palette,
                enabled: duration > 0.2 && !isExporting
            )
            .frame(height: 22)
            if duration > 0.2 {
                trimScrubRow
            }
            styleRow
            exportRow
            if isExporting, let preset = exportingPreset {
                progressRow(preset: preset)
            } else if let outcome {
                resultRow(outcome)
            } else if let exportError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5))
                    Text(exportError)
                        .font(.system(size: 10))
                        .lineLimit(2)
                }
                .foregroundStyle(palette.coral)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(palette.surface.opacity(0.92))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        )
        .task(id: url) {
            await loadMetadata()
        }
        .onDisappear {
            exportTask?.cancel()
        }
    }

    // MARK: - Trim header

    private var trimHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "scissors")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.accent)
            Text(metadata == nil ? "Loading video…".localized : "\(formatTimecode(trimStart)) – \(formatTimecode(trimEnd))")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.textPrimary)
            Spacer()
            if duration > 0.2 {
                Text(String(format: "%.1fs", trimmedDuration))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(palette.accentSoft))
            }
        }
    }

    private var trimScrubRow: some View {
        HStack(spacing: 8) {
            scrubField(title: "Start".localized, value: $trimStart, isStart: true)
            scrubField(title: "End".localized, value: $trimEnd, isStart: false)
        }
        .disabled(isExporting)
    }

    private func scrubField(title: String, value: Binding<Double>, isStart: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(palette.textTertiary)
            Spacer(minLength: 0)
            TextField("", value: Binding(
                get: { value.wrappedValue },
                set: { newValue in
                    let clamped = min(max(newValue, 0), duration)
                    if isStart {
                        value.wrappedValue = min(clamped, max(0, trimEnd - 0.2))
                    } else {
                        value.wrappedValue = max(clamped, min(duration, trimStart + 0.2))
                    }
                }
            ), format: .number.precision(.fractionLength(1)))
            .textFieldStyle(.plain)
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(palette.textSecondary)
            .frame(width: 42, alignment: .trailing)
            .multilineTextAlignment(.trailing)
            Text("s")
                .font(.system(size: 9.5))
                .foregroundStyle(palette.textTertiary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(palette.segmentBackground)
        )
    }

    // MARK: - Backdrop + aspect selector

    private var styleRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                ForEach(VideoBackdrop.allCases, id: \.self) { preset in
                    Button {
                        backdrop = preset
                    } label: {
                        backdropSwatch(preset)
                    }
                    .buttonStyle(.plain)
                    .help(preset.title)
                    .accessibilityLabel(preset.title)
                    .accessibilityAddTraits(backdrop == preset ? .isSelected : [])
                }
            }
            Spacer(minLength: 4)
            HStack(spacing: 2) {
                ForEach(VideoAspect.allCases, id: \.self) { item in
                    Button {
                        aspect = item
                    } label: {
                        Text(item.title == "Original" ? "Original".localized : item.title)
                            .font(.system(size: 9.5, weight: aspect == item ? .semibold : .medium))
                            .foregroundStyle(aspect == item ? palette.accent : palette.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background {
                                if aspect == item {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(palette.segmentActive)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(palette.hairline, lineWidth: 0.5)
                                        )
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(aspect == item ? .isSelected : [])
                }
            }
            .padding(2.5)
            .background(
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .fill(palette.segmentBackground)
            )
        }
        .disabled(isExporting)
        .opacity(isExporting ? 0.55 : 1)
    }

    private func backdropSwatch(_ preset: VideoBackdrop) -> some View {
        let hex = preset.swatchHexColors
        let selected = backdrop == preset
        return Circle()
            .fill(
                LinearGradient(
                    colors: hex.map { Color(hex: String(format: "%06X", $0)) },
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 17, height: 17)
            .overlay(
                Circle().strokeBorder(Color.white.opacity(preset == .midnight || preset == .ocean ? 0.28 : 0.6), lineWidth: 0.75)
            )
            .padding(2)
            .overlay(
                Circle()
                    .strokeBorder(palette.accent, lineWidth: selected ? 1.75 : 0)
            )
            .scaleEffect(selected ? 1.08 : 1.0)
            .animation(.easeOut(duration: 0.14), value: selected)
    }

    // MARK: - Export actions

    private var exportRow: some View {
        HStack(spacing: 6) {
            exportButton(
                preset: .master,
                title: "Export Master MP4".localized,
                shortTitle: "Master MP4",
                systemImage: "film",
                prominent: true
            )
            exportButton(
                preset: .social,
                title: "Export Social MP4".localized,
                shortTitle: "Social <3 MB",
                systemImage: "paperplane.fill",
                prominent: false
            )
            exportButton(
                preset: .gif,
                title: "Export Crisp GIF".localized,
                shortTitle: "Crisp GIF",
                systemImage: "photo.on.rectangle.angled",
                prominent: false
            )
        }
        .disabled(!hasValidRange || isExporting || metadata == nil)
        .opacity(metadata == nil ? 0.55 : 1)
    }

    private func exportButton(preset: VideoExportPreset, title: String, shortTitle: String, systemImage: String, prominent: Bool) -> some View {
        Button {
            startExport(preset)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(shortTitle)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(prominent ? Color.white : palette.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(prominent ? palette.accent : palette.glassCardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(prominent ? Color.white.opacity(0.22) : palette.hairline, lineWidth: 0.75)
                    )
            )
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    private func progressRow(preset: VideoExportPreset) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(exportLabel(preset))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                Button {
                    exportTask?.cancel()
                    exportingPreset = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textTertiary)
                }
                .buttonStyle(.plain)
                .help("Cancel".localized)
            }
            ProgressView(value: min(max(progress, 0), 1))
                .progressViewStyle(.linear)
                .tint(palette.accent)
        }
    }

    private func exportLabel(_ preset: VideoExportPreset) -> String {
        switch preset {
        case .master: return "Exporting Master MP4…".localized
        case .social: return "Exporting Social MP4…".localized
        case .gif: return "Exporting Crisp GIF…".localized
        }
    }

    private func resultRow(_ outcome: ExportOutcome) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(palette.emerald)
            VStack(alignment: .leading, spacing: 1) {
                Text(outcome.url.lastPathComponent)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(ByteCountFormatter.string(fromByteCount: outcome.byteSize, countStyle: .file)) · \(outcome.width)×\(outcome.height) · \(String(format: "%.1fs", outcome.duration))")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([outcome.url])
            } label: {
                Image(systemName: "folder")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 24, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.glassCardFill))
            }
            .buttonStyle(.plain)
            .help("Reveal in Finder".localized)

            Button {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(outcome.url.path, forType: .string)
                toast.show("Path copied".localized + ": " + outcome.url.lastPathComponent)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 24, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(palette.glassCardFill))
            }
            .buttonStyle(.plain)
            .help("Copy Path".localized)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(palette.emerald.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.emerald.opacity(0.28), lineWidth: 0.75)
                )
        )
    }

    // MARK: - Actions

    private func loadMetadata() async {
        exportTask?.cancel()
        exportingPreset = nil
        outcome = nil
        exportError = nil
        metadata = nil
        let accessed = url.startAccessingSecurityScopedResource()
        let meta = await CaptureThumbnail.videoMetadata(at: url)
        if accessed { url.stopAccessingSecurityScopedResource() }
        guard !Task.isCancelled else { return }
        metadata = meta
        let total = meta?.duration ?? 0
        trimStart = 0
        trimEnd = total
    }

    private func startExport(_ preset: VideoExportPreset) {
        guard let metadata, metadata.duration > 0 else { return }
        exportTask?.cancel()
        exportingPreset = preset
        progress = 0
        exportError = nil
        outcome = nil
        let sourceURL = url
        let start = trimStart
        let end = trimEnd
        let selectedBackdrop = backdrop
        let selectedAspect = aspect
        let ext = preset.preferredExtension
        let prefix = ShortcutsManager.shared.currentPrefix

        exportTask = Task {
            let stagedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("lumicat-export-\(UUID().uuidString).\(ext)")
            defer { try? FileManager.default.removeItem(at: stagedURL) }
            let accessed = sourceURL.startAccessingSecurityScopedResource()
            defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }
            do {
                let options = VideoBeautifyOptions(
                    backdrop: selectedBackdrop,
                    aspect: selectedAspect,
                    preset: preset,
                    trimStart: start,
                    trimEnd: min(end, metadata.duration)
                )
                let result = try await VideoBeautifyExporter.export(
                    input: sourceURL,
                    output: stagedURL,
                    options: options
                ) { value in
                    Task { @MainActor in
                        if self.exportingPreset == preset {
                            self.progress = value
                        }
                    }
                }
                try Task.checkCancellation()
                let savedURL = try await StorageManager.shared.saveExportedVideo(
                    from: stagedURL,
                    prefix: prefix,
                    fileExtension: ext
                )
                self.outcome = ExportOutcome(
                    url: savedURL,
                    preset: preset,
                    byteSize: result.byteSize,
                    width: result.width,
                    height: result.height,
                    duration: result.duration
                )
                self.exportingPreset = nil
                toast.show(exportLabel(preset).replacingOccurrences(of: "…", with: "") + " · " + savedURL.lastPathComponent)
            } catch is CancellationError {
                self.exportingPreset = nil
            } catch StorageError.saveCancelled {
                self.exportingPreset = nil
            } catch {
                self.exportError = error.localizedDescription
                self.exportingPreset = nil
            }
        }
    }

    private func formatTimecode(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let minutes = Int(clamped) / 60
        let remainder = clamped.truncatingRemainder(dividingBy: 60)
        return String(format: "%02d:%04.1f", minutes, remainder)
    }
}

// MARK: - Compact dual-handle trim slider

@available(macOS 12.3, *)
private struct TrimRangeSlider: View {
    @Binding var start: Double
    @Binding var end: Double
    let duration: Double
    let palette: StudioPalette
    let enabled: Bool

    @State private var activeHandle: Handle?

    private enum Handle { case start, end }
    private let minimumGap = 0.2

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let height = geo.size.height
            let midY = height / 2
            let safeDuration = max(duration, 0.01)
            let startX = CGFloat(min(max(start, 0), safeDuration) / safeDuration) * width
            let endX = CGFloat(min(max(end, 0), safeDuration) / safeDuration) * width
            let clampedStartX = min(max(startX, 5), width - 5)
            let clampedEndX = min(max(endX, 5), width - 5)

            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(palette.segmentBackground)
                    .frame(width: width, height: 6)
                    .position(x: width / 2, y: midY)

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [palette.accent.opacity(0.95), palette.accent.opacity(0.65)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(2, clampedEndX - clampedStartX), height: 6)
                    .position(x: (clampedStartX + clampedEndX) / 2, y: midY)

                handle(palette: palette, isActive: activeHandle == .start)
                    .position(x: clampedStartX, y: midY)

                handle(palette: palette, isActive: activeHandle == .end)
                    .position(x: clampedEndX, y: midY)
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard enabled else { return }
                        let x = min(max(value.location.x, 0), width)
                        let time = Double(x / width) * safeDuration
                        if activeHandle == nil {
                            activeHandle = abs(time - start) <= abs(time - end) ? .start : .end
                        }
                        switch activeHandle ?? .start {
                        case .start:
                            start = min(max(0, time), max(0, end - minimumGap))
                        case .end:
                            end = max(min(safeDuration, time), min(safeDuration, start + minimumGap))
                        }
                    }
                    .onEnded { _ in
                        activeHandle = nil
                    }
            )
            .opacity(enabled ? 1 : 0.5)
        }
    }

    private func handle(palette: StudioPalette, isActive: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.white)
                .frame(width: 11, height: 20)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(palette.accent.opacity(isActive ? 0.95 : 0.6), lineWidth: isActive ? 1.75 : 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 3, y: 1.5)
            VStack(spacing: 2) {
                Capsule().fill(palette.accent.opacity(0.7)).frame(width: 1.5, height: 4)
                Capsule().fill(palette.accent.opacity(0.7)).frame(width: 1.5, height: 4)
            }
        }
        .scaleEffect(isActive ? 1.1 : 1.0)
        .animation(.easeOut(duration: 0.12), value: isActive)
    }
}
