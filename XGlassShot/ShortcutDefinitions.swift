import Foundation

/// Pure shortcut catalogue (no UI/KeyboardShortcuts dependency) so defaults are unit-testable.
nonisolated enum AppShortcut: String, CaseIterable, Sendable {
    case captureScreenshot = "captureScreenshot"
    /// Persisted as `captureZone` for backwards compatibility; now drives Record MOV.
    case captureZone = "captureZone"
    case captureGIF = "captureGIF"
    case toggleQuality = "toggleQuality"
    case changePrefix = "changePrefix"

    struct Modifiers: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let command = Modifiers(rawValue: 1 << 0)
        static let shift = Modifiers(rawValue: 1 << 1)
        static let control = Modifiers(rawValue: 1 << 2)
        static let option = Modifiers(rawValue: 1 << 3)
    }

    struct DefaultCombo: Equatable, Sendable {
        let key: String
        let modifiers: Modifiers
    }

    var defaultCombo: DefaultCombo {
        switch self {
        case .captureScreenshot:
            return .init(key: "2", modifiers: [.command, .shift])
        case .captureZone:
            return .init(key: "4", modifiers: [.command, .shift])
        case .captureGIF:
            return .init(key: "5", modifiers: [.command, .shift])
        case .toggleQuality:
            return .init(key: "q", modifiers: [.control, .shift])
        case .changePrefix:
            return .init(key: "l", modifiers: [.command, .shift])
        }
    }

    var titleKey: String {
        switch self {
        case .captureScreenshot: return "Screenshot"
        case .captureZone: return "Record MOV"
        case .captureGIF: return "Record GIF"
        case .toggleQuality: return "Toggle quality"
        case .changePrefix: return "Filename prefix"
        }
    }
}

/// Pure, testable tooltip formatting shared by hover hints and shortcut views.
nonisolated enum ShortcutTooltipFormatter {
    /// Renders a default combination with the standard macOS modifier order.
    static func glyphs(for combo: AppShortcut.DefaultCombo) -> String {
        var result = ""
        if combo.modifiers.contains(.control) { result += "⌃" }
        if combo.modifiers.contains(.option) { result += "⌥" }
        if combo.modifiers.contains(.shift) { result += "⇧" }
        if combo.modifiers.contains(.command) { result += "⌘" }
        result += combo.key.uppercased()
        return result
    }

    /// "Rectangle (1)", "Undo (⌘Z)", "Record MOV (⇧⌘4)".
    static func tooltip(title: String, shortcut: String) -> String {
        "\(title) (\(shortcut))"
    }

    /// Live capture-control hint: "Screenshot (⇧⌘2) — Customize in Settings".
    static func tooltip(title: String, shortcut: String?, customizeHint: Bool = false) -> String {
        let trimmed = shortcut?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let base = trimmed.isEmpty
            ? "\(title) (No shortcut)"
            : tooltip(title: title, shortcut: trimmed)
        return customizeHint ? base + " — Customize in Settings" : base
    }
}
