import SwiftUI
import AppKit

@available(macOS 12.3, *)
struct CapturePreviewView: View {
    @ObservedObject var storageManager: StorageManager
    @ObservedObject private var overlayManager = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var historyManager = ClipboardRegisterManager.shared
    @ObservedObject private var shortcuts = ShortcutsManager.shared
    @ObservedObject private var settings = SettingsPresentation.shared
    @Environment(\.colorScheme) private var colorScheme

    // Action states
    @State private var isExtracting = false
    @State private var extractedText: String?
    private struct ExportRequest: Identifiable {
        let id = UUID()
        let url: URL
    }
    @State private var beautifulExport: ExportRequest?
    @State private var showOCRPopover = false

    private var displayedURL: URL? { historyManager.previewURL ?? storageManager.lastCaptureURL }
    private var previewThumbnail: NSImage? {
        historyManager.previewURL == nil ? storageManager.lastCaptureThumbnail : historyManager.previewThumbnail
    }
    private var isLoadingPreview: Bool {
        historyManager.previewURL == nil ? storageManager.isLoadingThumbnail : historyManager.isLoadingPreview
    }
    @State private var copiedImageURL: URL?
    @State private var copyFeedbackTask: Task<Void, Never>?
    @State private var copiedPathURL: URL?
    @State private var pathFeedbackTask: Task<Void, Never>?

    private var isImage: Bool {
        guard let url = displayedURL else { return false }
        return ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased())
    }

    private var prefixDisplayName: String {
        let sanitized = CaptureFileStore.sanitizedPrefix(shortcuts.currentPrefix)
        return sanitized.isEmpty ? "Prefix".localized : sanitized
    }

    var body: some View {
        VStack(spacing: 0) {
            previewArea
            dock
        }
        .sheet(item: $beautifulExport) { request in
            if let image = NSImage(contentsOf: request.url) {
                BeautifulExportView(sourceImage: image)
            } else {
                VStack(spacing: 16) {
                    Text("Preview unavailable".localized)
                    Button("Done".localized) { beautifulExport = nil }
                }.padding(24)
            }
        }
        .onChange(of: overlayManager.pendingPostAction) { _, _ in consumePostAction() }
        .onChange(of: displayedURL) { _, _ in
            copyFeedbackTask?.cancel()
            copiedImageURL = nil
            pathFeedbackTask?.cancel()
            copiedPathURL = nil
            showOCRPopover = false
            extractedText = nil
        }
        .onAppear { consumePostAction() }
        .onDisappear {
            copyFeedbackTask?.cancel()
            pathFeedbackTask?.cancel()
        }
    }

    // MARK: - Preview

    private var previewArea: some View {
        ZStack {
            Color.clear
            if let image = previewThumbnail {
                GeometryReader { geometry in
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: max(0, geometry.size.width - (historyManager.history.entries.isEmpty ? 36 : 104)),
                               height: max(0, geometry.size.height - 36))
                        .clipShape(.rect(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.20), radius: 18, x: 0, y: 8)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.22 : 0.10), radius: 3, x: 0, y: 1)
                        .padding(.horizontal, historyManager.history.entries.isEmpty ? 18 : 52)
                        .padding(.vertical, 18)
                }
                .accessibilityLabel("Capture preview".localized)
            } else if isLoadingPreview {
                ProgressView().controlSize(.small)
            } else {
                emptyState
            }
        }
        .overlay {
            if !historyManager.history.entries.isEmpty {
                HStack {
                    GlassCircleButton(title: "Previous image".localized, symbol: "chevron.left") {
                        historyManager.browse(.older, from: displayedURL)
                    }
                    .disabled(!historyManager.canBrowse(.older, from: displayedURL))
                    Spacer()
                    GlassCircleButton(title: "Next image".localized, symbol: "chevron.right") {
                        historyManager.browse(.newer, from: displayedURL)
                    }
                    .disabled(!historyManager.canBrowse(.newer, from: displayedURL))
                }
                .padding(.horizontal, 10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: displayedURL == nil ? "viewfinder" : "photo")
                .font(.system(size: 36, weight: .ultraLight))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(spacing: 5) {
                Text(displayedURL == nil ? "Your next great capture".localized : "Preview unavailable".localized)
                    .font(.system(size: 15, weight: .medium))
                Text("Choose an area on any display".localized)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Text("⌘ ⇧ 2")
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 5))
        }
        .padding(.horizontal, 24).padding(.vertical, 20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.primary.opacity(0.08), lineWidth: 0.8))
        .padding(20)
    }

    // MARK: - Unified Dock

    private var dock: some View {
        VStack(spacing: 9) {
            if let url = displayedURL {
                ViewThatFits(in: .horizontal) {
                    actionBar(url: url, labelStyle: .titleAndIcon, horizontalPadding: 12)
                    actionBar(url: url, labelStyle: .titleOnly, horizontalPadding: 10)
                    actionBar(url: url, labelStyle: .iconOnly, horizontalPadding: 9)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                metadataBar(url: url)
            } else {
                metadataBar(url: nil)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .glassDock()
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func metadataBar(url: URL?) -> some View {
        HStack(spacing: 6) {
            if let url {
                Text(url.lastPathComponent)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.84))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .help(url.path)
                if let position = historyManager.history.position(of: url) {
                    Text("\(position + 1)/\(historyManager.history.entries.count)")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityLabel("Capture history".localized)
                        .accessibilityValue("\(position + 1) / \(historyManager.history.entries.count)")
                }
                Text(url.pathExtension.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Rectangle()
                    .fill(.primary.opacity(0.12))
                    .frame(width: 1, height: 11)
            } else {
                Text("Ready to capture".localized)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            DockMetadataButton(help: storageManager.defaultSaveDirectory.path, action: {
                Task { await storageManager.selectSaveDirectory() }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "folder").frame(width: 14)
                    Text(storageManager.defaultSaveDirectory.lastPathComponent)
                        .lineLimit(1).truncationMode(.middle)
                }
                .frame(width: 74, alignment: .leading)
            }
            .fixedSize(horizontal: true, vertical: false)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            DockMetadataButton(help: "Filename prefix".localized, action: {
                shortcuts.showSaveDestinationEditor()
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "tag").frame(width: 14)
                    Text(prefixDisplayName)
                        .lineLimit(1).truncationMode(.middle)
                }
                .frame(width: 68, alignment: .leading)
            }
            .fixedSize(horizontal: true, vertical: false)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)

            DockMetadataButton(help: "Keyboard shortcuts".localized + " (⌘/)", action: {
                settings.show(.shortcuts)
            }) {
                Image(systemName: "keyboard")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 18, height: 16)
            }
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Keyboard shortcuts".localized)
            .foregroundStyle(.secondary)

            Picker("Image quality".localized, selection: $shortcuts.captureQuality) {
                ForEach(CaptureQuality.allCases, id: \.self) { quality in
                    Text(quality.title).tag(quality)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .controlSize(.small)
            .font(.system(size: 11))
            .help(AppShortcut.toggleQuality.hint)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func actionBar(url: URL, labelStyle: some LabelStyle, horizontalPadding: CGFloat) -> some View {
        HStack(spacing: 8) {
            GlassPillButton(prominent: true, horizontalPadding: horizontalPadding, action: {
                if isImage {
                    copyImage(at: url)
                } else { NSWorkspace.shared.open(url) }
            }) {
                Label(isImage ? (copiedImageURL == url ? "Copied!".localized : "Copy image".localized) : "Open recording".localized,
                      systemImage: isImage ? (copiedImageURL == url ? "checkmark" : "doc.on.doc") : "play.fill")
                    .labelStyle(labelStyle)
                    .font(.system(size: 12, weight: .semibold))
            }
            .help(isImage ? "Copy image".localized : "Open recording".localized)
            .disabled(isImage && previewThumbnail == nil)

            GlassPillButton(horizontalPadding: horizontalPadding, action: { copyPath(at: url) }) {
                Label(copiedPathURL == url ? "Copied!".localized : "Copy Path".localized,
                      systemImage: copiedPathURL == url ? "checkmark" : "link")
                    .labelStyle(labelStyle)
                    .font(.system(size: 12, weight: .medium))
            }
            .help(copiedPathURL == url ? "Copied!".localized : "Copy Path".localized)

            if isImage {
                GlassPillButton(horizontalPadding: horizontalPadding, action: { runOCR() }) {
                    Label(isExtracting ? "Extracting…".localized : "Copy Text".localized, systemImage: "text.viewfinder")
                        .labelStyle(labelStyle)
                        .font(.system(size: 12, weight: .medium))
                }
                .disabled(isExtracting)
                .help("Copy Text".localized)
                .popover(isPresented: $showOCRPopover, arrowEdge: .bottom) { ocrPopoverContent }

                GlassPillButton(horizontalPadding: horizontalPadding, action: { beautifulExport = ExportRequest(url: url) }) {
                    Label("Beautify".localized, systemImage: "paintbrush.pointed")
                        .labelStyle(labelStyle)
                        .font(.system(size: 12, weight: .medium))
                }
                .help("Beautify".localized)
            }

            GlassPillButton(horizontalPadding: horizontalPadding, action: { NSWorkspace.shared.activateFileViewerSelecting([url]) }) {
                Label("reveal_file".localized, systemImage: "folder")
                    .labelStyle(labelStyle)
                    .font(.system(size: 12, weight: .medium))
            }
            .help("reveal_file".localized)
        }
    }

    private func copyImage(at url: URL) {
        guard historyManager.copyImage(at: url) else { return }
        copyFeedbackTask?.cancel()
        copiedImageURL = url
        copyFeedbackTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copiedImageURL = nil
        }
    }

    private func copyPath(at url: URL) {
        guard CapturePathClipboard.copyPath(of: url) else { return }
        pathFeedbackTask?.cancel()
        copiedPathURL = url
        pathFeedbackTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            copiedPathURL = nil
        }
    }

    private func consumePostAction() {
        guard let request = overlayManager.pendingPostAction else { return }
        overlayManager.pendingPostAction = nil
        switch request.action {
        case .copyText: runOCR(url: request.url)
        case .beautify:
            beautifulExport = ExportRequest(url: request.url)
        case .none: break
        }
    }

    // MARK: - Sub-views

    @ViewBuilder
    private var ocrPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Extracted Text".localized)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Spacer()
                if let text = extractedText, !text.isEmpty {
                    Button("Copy".localized) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        showOCRPopover = false
                    }
                    .buttonStyle(PlainButtonStyle())
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundColor(.accentColor)
                }
            }
            if let text = extractedText {
                if text.isEmpty {
                    Text("No text found in this image.".localized)
                        .font(Theme.fontSecondary)
                        .foregroundColor(.secondary)
                } else {
                    ScrollView {
                        Text(text)
                            .font(Theme.fontMono)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    // MARK: - Actions

    private func runOCR(url sourceURL: URL? = nil) {
        guard let url = sourceURL ?? displayedURL else { return }
        isExtracting = true
        extractedText = nil
        showOCRPopover = false
        Task {
            do {
                let text = try await OCRManager.shared.extractText(from: url)
                guard displayedURL == url else { isExtracting = false; return }
                extractedText = text
                if !text.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    // Store in clipboard register so the menu bar can show it
                    ClipboardRegisterManager.shared.setOCRText(text, forURL: url)
                }
            } catch {
                guard displayedURL == url else { isExtracting = false; return }
                extractedText = error.localizedDescription
            }
            isExtracting = false
            showOCRPopover = true
        }
    }

}
