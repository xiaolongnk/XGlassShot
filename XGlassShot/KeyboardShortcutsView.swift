import SwiftUI
import KeyboardShortcuts

struct KeyboardShortcutsView: View {
    @ObservedObject var shortcutsManager: ShortcutsManager
    @ObservedObject private var localization = LocalizationManager.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Available even when XGlassShot is in the background.".localized)
                Text("Click to change · Esc cancels · Delete clears".localized)
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)

            VStack(spacing: 6) {
                ForEach(AppShortcut.allCases, id: \.self) { action in
                    let actionConflicts = shortcutsManager.conflicts(for: action)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 12) {
                            Text(action.title)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            KeyboardShortcuts.Recorder(for: action.name) { _ in
                                shortcutsManager.shortcutDidChange()
                            }
                            .shortcutValidation { shortcut in
                                shortcutsManager.isShortcutInUse(shortcut, for: action)
                                    ? .disallow(reason: "Shortcut already in use".localized + "\n" + "Choose a different combination for each action.".localized)
                                    : .allow
                            }
                            .frame(width: 130)
                            .accessibilityLabel(action.title)
                        }
                        .font(.system(size: 12))

                        ForEach(Array(actionConflicts.enumerated()), id: \.offset) { _, conflict in
                            conflictBadge(for: conflict)
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
            }
            Divider().padding(.vertical, 2)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("In XGlassShot".localized).fontWeight(.semibold)
                    shortcutRow("Settings".localized, keys: "⌘,")
                    shortcutRow("Keyboard shortcuts".localized, keys: "⌘/")
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                VStack(alignment: .leading, spacing: 4) {
                    Text("While selecting an area".localized).fontWeight(.semibold)
                    shortcutRow("Confirm selection".localized, keys: "↩")
                    shortcutRow("Cancel".localized, keys: "Esc")
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .font(.system(size: 10))
            HStack {
                Button("Restore defaults".localized) { shortcutsManager.restoreDefaultShortcuts() }
                    .controlSize(.small)
                    .disabled(AppShortcut.allCases.allSatisfy(\.usesDefaultShortcut))
                Spacer(minLength: 8)
                Text("⌘ Command · ⇧ Shift · ⌃ Control".localized)
                    .font(.system(size: 9)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func conflictBadge(for conflict: ShortcutConflictKind) -> some View {
        switch conflict {
        case .macOSSystem(let labelKey, let glyphs):
            let text = String(format: "May conflict with %@ (%@)".localized, labelKey.localized, glyphs)
            let foreground = colorScheme == .dark ? Color(hex: "FFD60A") : Color(hex: "9A5B00")
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                Text(text)
                    .font(.system(size: 10, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.orange.opacity(colorScheme == .dark ? 0.16 : 0.11), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.orange.opacity(colorScheme == .dark ? 0.36 : 0.28), lineWidth: 0.5))
            .accessibilityLabel(text)
        case .occupiedByAnotherApp:
            let text = "Shortcut occupied by another app".localized
            HStack(spacing: 4) {
                Image(systemName: "bolt.horizontal.circle.fill")
                    .font(.system(size: 9))
                Text(text)
                    .font(.system(size: 10, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Color.orange)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.orange.opacity(0.14), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.5))
            .accessibilityLabel(text)
        }
    }

    private func shortcutRow(_ title: String, keys: String) -> some View {
        HStack(spacing: 6) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(keys)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(.quaternary, in: .rect(cornerRadius: 4))
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }
}
