import SwiftUI
import AppKit

/// Symmetric right-rail text clipboard history (mirrors the 178pt image history rail).
struct TextClipboardRailView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var toast: ToastPresenter
    let palette: StudioPalette

    @ObservedObject private var localization = LocalizationManager.shared
    @ObservedObject private var appearance = AppAppearance.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var query = ""

    private var filteredEntries: [TextClipboardEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return store.entries }
        return store.entries.filter { $0.text.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Clipboard".localized)
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .tracking(0.5)
                    .foregroundStyle(palette.textTertiary)
                Spacer()
                Text("\(store.entries.count)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            searchField
                .padding(.horizontal, 10)
                .padding(.bottom, 8)

            if store.entries.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(palette.textTertiary)
                    Text("Copy text to start".localized)
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                Spacer()
            } else if filteredEntries.isEmpty {
                Spacer()
                Text("No matches".localized)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredEntries) { entry in
                            TextClipboardCard(
                                entry: entry,
                                palette: palette,
                                onCopy: { copy(entry) },
                                onTogglePin: { store.togglePin(entry.id) },
                                onDelete: { store.remove(entry.id) }
                            )
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .padding(.bottom, 12)
                }
            }
        }
        .frame(width: 178)
        .background {
            if reduceTransparency {
                palette.windowBackground
            } else {
                ZStack {
                    GlassView(material: .sidebar, blendingMode: .behindWindow)
                    palette.sidebarGlassVeil
                        .opacity(max(0.35, 1.0 - appearance.transparency * 0.7))
                }
            }
        }
        .overlay(alignment: .top) {
            LinearGradient(
                colors: [Color.white.opacity(palette.isDark ? 0.20 : 0.55), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 0.75)
            .allowsHitTesting(false)
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(reduceTransparency ? palette.hairline : palette.glassDivider)
                .frame(width: 0.5)
        }
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.textTertiary)

            TextField("Search clipboard".localized, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.textTertiary)
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .help("Clear".localized)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.segmentBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(palette.hairline, lineWidth: 0.5)
                )
        )
    }

    private func copy(_ entry: TextClipboardEntry) {
        guard store.copyToPasteboard(entry) else { return }
        toast.show("Copied".localized, duration: 0.8)
    }
}

private struct TextClipboardCard: View {
    let entry: TextClipboardEntry
    let palette: StudioPalette
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var relativeTime: String {
        entry.createdAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onCopy) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(entry.text)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.trailing, (isHovered || entry.isPinned) ? 26 : 0)

                    HStack(spacing: 4) {
                        Text("\(entry.characterCount) \("chars".localized)")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textTertiary)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(relativeTime)
                            .font(.system(size: 9.5))
                            .foregroundStyle(palette.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(palette.glassCardFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(isHovered ? palette.hoverBackground : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    isHovered ? palette.accent.opacity(0.45) : palette.glassSpecularRim,
                                    lineWidth: isHovered ? 1 : 0.5
                                )
                        )
                        .shadow(color: isHovered ? palette.previewShadow.opacity(0.28) : .clear, radius: 4, y: 1.5)
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Copy".localized)

            if isHovered || entry.isPinned {
                HStack(spacing: 1) {
                    Button(action: onTogglePin) {
                        Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(entry.isPinned ? palette.accent : palette.textSecondary)
                            .frame(width: 20, height: 20)
                            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .help(entry.isPinned ? "Unpin".localized : "Pin".localized)

                    if isHovered {
                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 20, height: 20)
                                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .help("Delete".localized)
                    }
                }
                .padding(2)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.pillBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.hairline, lineWidth: 0.5)
                        )
                )
                .padding(5)
                .transition(.opacity)
            }
        }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovered)
    }
}
