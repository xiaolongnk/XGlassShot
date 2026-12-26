import SwiftUI
import AppKit
import UniformTypeIdentifiers

@available(macOS 12.3, *)
struct BeautifulExportView: View {
    let sourceImage: NSImage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var options = BeautifulExportCompositor.Options()
    @State private var selectedPreset: BeautifulExportCompositor.Options.GradientPreset = .studioOntide
    @State private var blurModeEnabled = false
    @State private var activeBlurStyle: BeautifulExportCompositor.BlurStyle = .gaussian
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    @State private var toastMessage: String?
    @State private var toastToken: UUID?

    private var composited: NSImage? {
        BeautifulExportCompositor.compose(image: sourceImage, options: options)
    }

    private var motionAnimation: Animation? {
        reduceMotion ? nil : Theme.springStandard
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                // Header
                HStack {
                    HStack(spacing: 8) {
                        Text("Beautiful Export".localized)
                            .font(Theme.fontPrimary)
                            .foregroundColor(Theme.textPrimary(for: colorScheme))
                        Text("Studio FX".localized)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16))
                            .foregroundColor(.accentColor)
                            .clipShape(Capsule())
                    }
                    Spacer()
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(Theme.textSecondary(for: colorScheme).opacity(0.45))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)

                Divider().opacity(0.25)

                ScrollView {
                    VStack(spacing: 22) {
                        // Privacy Blur Toolbar
                        privacyBlurToolbar

                        // Live Interactive Preview
                        previewCanvas

                        // Studio Mesh / Aurora backdrops
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Studio Backdrops".localized)
                                .font(Theme.fontCaption)
                                .foregroundColor(Theme.textSecondary(for: colorScheme))
                                .textCase(.uppercase)
                                .tracking(0.5)

                            HStack(spacing: 10) {
                                ForEach(BeautifulExportCompositor.Options.GradientPreset.studioPresets) { preset in
                                    gradientSwatch(preset)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // Classic backdrops
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Classic Backdrops".localized)
                                .font(Theme.fontCaption)
                                .foregroundColor(Theme.textSecondary(for: colorScheme))
                                .textCase(.uppercase)
                                .tracking(0.5)

                            HStack(spacing: 10) {
                                ForEach(BeautifulExportCompositor.Options.GradientPreset.classicPresets) { preset in
                                    gradientSwatch(preset)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        // Padding slider
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Padding".localized)
                                    .font(Theme.fontCaption)
                                    .foregroundColor(Theme.textSecondary(for: colorScheme))
                                    .textCase(.uppercase)
                                    .tracking(0.5)
                                Spacer()
                                Text("\(Int(options.padding))px")
                                    .font(Theme.fontMono)
                                    .foregroundColor(Theme.textCaption(for: colorScheme))
                            }
                            Slider(value: $options.padding, in: 0...96, step: 8)
                                .tint(.accentColor)
                        }

                        // Corner radius slider
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Corner Radius".localized)
                                    .font(Theme.fontCaption)
                                    .foregroundColor(Theme.textSecondary(for: colorScheme))
                                    .textCase(.uppercase)
                                    .tracking(0.5)
                                Spacer()
                                Text("\(Int(options.cornerRadius))px")
                                    .font(Theme.fontMono)
                                    .foregroundColor(Theme.textCaption(for: colorScheme))
                            }
                            Slider(value: $options.cornerRadius, in: 0...32, step: 4)
                                .tint(.accentColor)
                        }

                        // FX toggles
                        HStack(spacing: 16) {
                            Toggle("Ambient Shadow".localized, isOn: $options.ambientShadowEnabled)
                            Toggle("Glass Rim".localized, isOn: $options.glassHighlightEnabled)
                            Toggle("Film Grain".localized, isOn: $options.filmGrainEnabled)
                        }
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(22)
                }

                Divider().opacity(0.25)

                HStack(spacing: 10) {
                    Button(action: { saveToDisk(format: .png) }) {
                        Label("Save PNG".localized, systemImage: "square.and.arrow.down")
                    }
                    .modifier(CaptureActionStyle(prominent: false))

                    Button(action: { saveToDisk(format: .jpeg) }) {
                        Label("Save JPG".localized, systemImage: "photo")
                    }
                    .modifier(CaptureActionStyle(prominent: false))

                    Spacer()

                    Button(action: copyToClipboard) {
                        Label("Copy PNG".localized, systemImage: "doc.on.clipboard")
                    }
                    .modifier(CaptureActionStyle(prominent: true))
                }
                .padding(16)
            }

            // Spring-animated floating HUD toast
            if let message = toastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(message)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Theme.textPrimary(for: colorScheme))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.22 : 0.45), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 14, x: 0, y: 6)
                .padding(.bottom, 74)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: 480, height: 610)
        .background(GlassSurface())
        .onExitCommand { dismiss() }
    }

    private var privacyBlurToolbar: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(motionAnimation) {
                    blurModeEnabled.toggle()
                    dragStart = nil
                    dragCurrent = nil
                }
            } label: {
                Label(
                    blurModeEnabled ? "Done Blurring".localized : "Privacy Blur".localized,
                    systemImage: blurModeEnabled ? "checkmark" : "eye.slash"
                )
                .font(.system(size: 11.5, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(blurModeEnabled ? Color.accentColor : Color.secondary.opacity(0.14))
                .foregroundColor(blurModeEnabled ? .white : Theme.textPrimary(for: colorScheme))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)

            if blurModeEnabled || !options.blurRegions.isEmpty {
                Picker("", selection: $activeBlurStyle) {
                    ForEach(BeautifulExportCompositor.BlurStyle.allCases) { style in
                        Text(style.label.localized).tag(style)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 146)
            }

            Spacer()

            if !options.blurRegions.isEmpty {
                Button("Undo".localized) {
                    withAnimation(motionAnimation) {
                        _ = options.blurRegions.popLast()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.accentColor)

                Button("Clear".localized) {
                    withAnimation(motionAnimation) {
                        options.blurRegions.removeAll()
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private var previewCanvas: some View {
        if let result = composited {
            GeometryReader { geo in
                let displaySize = fitSize(result.size, in: geo.size)
                let originX = (geo.size.width - displaySize.width) / 2
                let originY = (geo.size.height - displaySize.height) / 2
                let imgFrame = CGRect(x: originX, y: originY, width: displaySize.width, height: displaySize.height)

                ZStack(alignment: .topLeading) {
                    Image(nsImage: result)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: displaySize.width, height: displaySize.height)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: Theme.cardShadowDepth(for: colorScheme), radius: 6, x: 0, y: 3)
                        .shadow(color: Theme.cardShadowElevation(for: colorScheme), radius: 20, x: 0, y: 10)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                        .animation(motionAnimation, value: options.padding)
                        .animation(motionAnimation, value: options.cornerRadius)

                    if blurModeEnabled, let start = dragStart, let current = dragCurrent {
                        let rect = CGRect(
                            x: min(start.x, current.x),
                            y: min(start.y, current.y),
                            width: abs(current.x - start.x),
                            height: abs(current.y - start.y)
                        )
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.accentColor.opacity(0.18))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            )
                            .frame(width: rect.width, height: rect.height)
                            .offset(x: rect.minX, y: rect.minY)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            guard blurModeEnabled else { return }
                            if dragStart == nil { dragStart = value.startLocation }
                            dragCurrent = value.location
                        }
                        .onEnded { value in
                            guard blurModeEnabled else { return }
                            defer {
                                dragStart = nil
                                dragCurrent = nil
                            }
                            let rawRect = CGRect(
                                x: min(value.startLocation.x, value.location.x),
                                y: min(value.startLocation.y, value.location.y),
                                width: abs(value.location.x - value.startLocation.x),
                                height: abs(value.location.y - value.startLocation.y)
                            )
                            if let norm = mapCanvasRectToImageNormalized(
                                rawRect,
                                canvasImageFrame: imgFrame,
                                sourceSize: sourceImage.size,
                                padding: options.padding
                            ) {
                                options.blurRegions.append(
                                    BeautifulExportCompositor.PrivacyBlurRect(
                                        normalizedRect: norm,
                                        style: activeBlurStyle,
                                        intensity: activeBlurStyle == .gaussian ? 18 : 16
                                    )
                                )
                            }
                        }
                )
            }
            .frame(height: 290)
        }
    }

    @ViewBuilder
    private func gradientSwatch(_ preset: BeautifulExportCompositor.Options.GradientPreset) -> some View {
        let colors = preset.colors.map { Color(nsColor: $0) }
        let isSelected = selectedPreset == preset
        Button {
            withAnimation(motionAnimation) {
                selectedPreset = preset
                options.backgroundStyle = .gradient(preset)
            }
        } label: {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 52, height: 42)
                .overlay(
                    // Subtle specular sheen
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.0)],
                        startPoint: .topLeading,
                        endPoint: .center
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSelected ? Color.accentColor : Color.white.opacity(0.18), lineWidth: isSelected ? 2.5 : 1)
                )
                .scaleEffect(isSelected ? 1.06 : 1.0)
        }
        .buttonStyle(.plain)
        .help(preset.label.localized)
        .accessibilityLabel(preset.label.localized)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func fitSize(_ imageSize: NSSize, in bounds: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return bounds
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    private func mapCanvasRectToImageNormalized(
        _ rectInView: CGRect,
        canvasImageFrame: CGRect,
        sourceSize: NSSize,
        padding: CGFloat
    ) -> CGRect? {
        let totalW = sourceSize.width + padding * 2
        let totalH = sourceSize.height + padding * 2
        guard totalW > 0, totalH > 0, canvasImageFrame.width > 0, canvasImageFrame.height > 0 else { return nil }

        let innerFrame = CGRect(
            x: canvasImageFrame.minX + (padding / totalW) * canvasImageFrame.width,
            y: canvasImageFrame.minY + (padding / totalH) * canvasImageFrame.height,
            width: (sourceSize.width / totalW) * canvasImageFrame.width,
            height: (sourceSize.height / totalH) * canvasImageFrame.height
        )
        let clipped = rectInView.intersection(innerFrame)
        guard !clipped.isNull, clipped.width > 6, clipped.height > 6 else { return nil }

        return CGRect(
            x: (clipped.minX - innerFrame.minX) / innerFrame.width,
            y: (clipped.minY - innerFrame.minY) / innerFrame.height,
            width: clipped.width / innerFrame.width,
            height: clipped.height / innerFrame.height
        )
    }

    private func encodeImage(_ image: NSImage, as type: UTType) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        if type == .jpeg {
            return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.90])
        }
        return rep.representation(using: .png, properties: [:])
    }

    private func formatByteCount(_ count: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
    }

    private func showToast(_ text: String) {
        let token = UUID()
        toastToken = token
        withAnimation(motionAnimation) {
            toastMessage = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            guard toastToken == token else { return }
            withAnimation(motionAnimation) {
                toastMessage = nil
            }
        }
    }

    private func copyToClipboard() {
        guard let result = composited, let pngData = encodeImage(result, as: .png) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(pngData, forType: .png)
        showToast("\("Copied PNG".localized) · \(formatByteCount(pngData.count))")
    }

    private func saveToDisk(format: UTType) {
        guard let result = composited, let data = encodeImage(result, as: format) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format]
        panel.nameFieldStringValue = format == .jpeg ? "GlassCap-Studio.jpg" : "GlassCap-Studio.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            let label = format == .jpeg ? "Saved JPG".localized : "Saved PNG".localized
            showToast("\(label) · \(formatByteCount(data.count))")
        } catch {
            showToast(error.localizedDescription)
        }
    }
}
