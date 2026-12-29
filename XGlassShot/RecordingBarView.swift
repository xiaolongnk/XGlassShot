import SwiftUI
import AppKit

/// Floating studio recording bar shown ONLY while a recording is active.
/// Static screenshot preview stays 100% clean: zero video/trim/audio controls.
@available(macOS 12.3, *)
struct RecordingBarView: View {
    let palette: StudioPalette

    @ObservedObject private var shortcuts = ShortcutsManager.shared
    @ObservedObject private var overlay = OverlayManager.shared
    @ObservedObject private var localization = LocalizationManager.shared
    @AppStorage(GlassCapPreferences.recordSystemAudioKey)
    private var recordSystemAudio = GlassCapPreferences.defaultRecordSystemAudio
    @AppStorage(GlassCapPreferences.recordMicrophoneKey)
    private var recordMicrophone = GlassCapPreferences.defaultRecordMicrophone

    @State private var startedAt = Date()

    var body: some View {
        TimelineView(.periodic(from: startedAt, by: 0.5)) { context in
            HStack(spacing: 8) {
                recordingIndicator(now: context.date)
                divider
                qualityPills
                divider
                audioPills
                divider
                stopButton
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(palette.surface.opacity(0.96))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(palette.coral.opacity(0.35), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
            )
        }
        .onAppear { startedAt = Date() }
    }

    private var divider: some View {
        Rectangle()
            .fill(palette.hairline)
            .frame(width: 0.75, height: 18)
    }

    private func recordingIndicator(now: Date) -> some View {
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        let minutes = Int(elapsed) / 60
        let seconds = Int(elapsed) % 60
        return HStack(spacing: 5) {
            Circle()
                .fill(palette.coral)
                .frame(width: 7, height: 7)
                .shadow(color: palette.coral.opacity(0.6), radius: 3)
            Text("REC")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.coral)
            Text(String(format: "%02d:%02d", minutes, seconds))
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
        }
    }

    private var qualityPills: some View {
        HStack(spacing: 2) {
            ForEach(CaptureQuality.allCases, id: \.self) { quality in
                let selected = shortcuts.captureQuality == quality
                Button {
                    shortcuts.captureQuality = quality
                } label: {
                    Text(quality == .ultra4k ? "4K" : "1080p")
                        .font(.system(size: 10, weight: selected ? .bold : .medium, design: .rounded))
                        .foregroundStyle(selected ? Color.white : palette.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background {
                            if selected {
                                Capsule().fill(palette.accent)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(quality.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(quality == .ultra4k ? "4K Ultra HD · 24–35 Mbps" : "1080p Full HD · 12–16 Mbps")
            }
        }
        .padding(2)
        .background(Capsule().fill(palette.segmentBackground))
    }

    private var audioPills: some View {
        HStack(spacing: 4) {
            audioPill(
                title: "System Audio".localized,
                systemImage: "speaker.wave.2.fill",
                isOn: $recordSystemAudio
            )
            audioPill(
                title: "Microphone".localized,
                systemImage: "mic.fill",
                isOn: $recordMicrophone
            )
        }
    }

    private func audioPill(title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isOn.wrappedValue ? Color.white : palette.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule()
                    .fill(isOn.wrappedValue ? palette.emerald : palette.segmentBackground)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    private var stopButton: some View {
        Button {
            Task { await overlay.stopRecording() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 9, weight: .bold))
                Text("Stop".localized)
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(Capsule().fill(palette.coral))
        }
        .buttonStyle(.plain)
        .help("Stop Recording".localized)
    }
}
