import Foundation
import Carbon.HIToolbox

/// Normalized Carbon virtual key code + modifier set for sandbox-safe shortcut conflict detection.
nonisolated struct ShortcutKeyCombo: Equatable, Hashable, Sendable {
    let keyCode: UInt32
    let modifiers: AppShortcut.Modifiers

    init(keyCode: UInt32, modifiers: AppShortcut.Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init?(defaultCombo: AppShortcut.DefaultCombo) {
        guard let keyCode = Self.keyCode(for: defaultCombo.key) else { return nil }
        self.keyCode = keyCode
        self.modifiers = defaultCombo.modifiers
    }

    /// Converts Carbon modifier flags (`cmdKey`, `shiftKey`, `controlKey`, `optionKey`)
    /// into the normalized `AppShortcut.Modifiers` option set.
    static func modifiers(fromCarbon carbonFlags: UInt32) -> AppShortcut.Modifiers {
        var result: AppShortcut.Modifiers = []
        if carbonFlags & UInt32(cmdKey) != 0 { result.insert(.command) }
        if carbonFlags & UInt32(shiftKey) != 0 { result.insert(.shift) }
        if carbonFlags & UInt32(controlKey) != 0 { result.insert(.control) }
        if carbonFlags & UInt32(optionKey) != 0 { result.insert(.option) }
        return result
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        if modifiers.contains(.command) { result |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { result |= UInt32(shiftKey) }
        if modifiers.contains(.control) { result |= UInt32(controlKey) }
        if modifiers.contains(.option) { result |= UInt32(optionKey) }
        return result
    }

    var glyphString: String {
        var result = ""
        if modifiers.contains(.control) { result += "⌃" }
        if modifiers.contains(.option) { result += "⌥" }
        if modifiers.contains(.shift) { result += "⇧" }
        if modifiers.contains(.command) { result += "⌘" }
        result += Self.displayKey(for: keyCode)
        return result
    }

    static func keyCode(for key: String) -> UInt32? {
        switch key.lowercased() {
        case "1": return UInt32(kVK_ANSI_1)
        case "2": return UInt32(kVK_ANSI_2)
        case "3": return UInt32(kVK_ANSI_3)
        case "4": return UInt32(kVK_ANSI_4)
        case "5": return UInt32(kVK_ANSI_5)
        case "q": return UInt32(kVK_ANSI_Q)
        case "w": return UInt32(kVK_ANSI_W)
        case "h": return UInt32(kVK_ANSI_H)
        case "c": return UInt32(kVK_ANSI_C)
        case "v": return UInt32(kVK_ANSI_V)
        case "x": return UInt32(kVK_ANSI_X)
        case "l": return UInt32(kVK_ANSI_L)
        case "space": return UInt32(kVK_Space)
        default: return nil
        }
    }

    static func displayKey(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_L: return "L"
        case kVK_Space: return "Space"
        default: return ""
        }
    }
}

/// Describes a non-blocking global shortcut warning displayed beneath a shortcut row.
nonisolated enum ShortcutConflictKind: Equatable, Sendable {
    /// Layer 1: collides with a known macOS reserved or enabled symbolic hotkey.
    case macOSSystem(labelKey: String, glyphs: String)
    /// Layer 2: `RegisterEventHotKey` returned an `OSStatus` != `noErr`.
    case occupiedByAnotherApp(status: OSStatus)

    var isSystemConflict: Bool {
        if case .macOSSystem = self { return true }
        return false
    }

    var isOccupancyConflict: Bool {
        if case .occupiedByAnotherApp = self { return true }
        return false
    }
}

/// Two-layer, sandbox-safe global shortcut conflict detector.
nonisolated enum ShortcutConflictDetector {
    /// Well-known macOS reserved shortcuts (labelKey is a `Localizable.json` key).
    static let reservedSystemShortcuts: [ShortcutKeyCombo: String] = [
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_3), modifiers: [.command, .shift]): "macOS Screenshot",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_4), modifiers: [.command, .shift]): "macOS Screenshot",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_5), modifiers: [.command, .shift]): "macOS Screen Recording",
        ShortcutKeyCombo(keyCode: UInt32(kVK_Space), modifiers: [.command]): "Spotlight",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_Q), modifiers: [.command, .control]): "Lock Screen",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_Q), modifiers: [.command]): "Quit App",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_W), modifiers: [.command]): "Close Window",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_H), modifiers: [.command]): "Hide App",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: [.command]): "Copy",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: [.command]): "Paste",
        ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_X), modifiers: [.command]): "Cut"
    ]

    /// Queries enabled macOS symbolic hotkeys via Carbon's sandbox-safe `CopySymbolicHotKeys`.
    static func enabledSymbolicHotKeys() -> Set<ShortcutKeyCombo> {
        var unmanagedArray: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanagedArray) == noErr,
              let array = unmanagedArray?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }

        var enabled = Set<ShortcutKeyCombo>()
        for entry in array {
            guard let isEnabled = entry[kHISymbolicHotKeyEnabled] as? Bool, isEnabled,
                  let keyCodeNum = entry[kHISymbolicHotKeyCode] as? NSNumber,
                  let modifiersNum = entry[kHISymbolicHotKeyModifiers] as? NSNumber else {
                continue
            }
            let keyCode = keyCodeNum.uint32Value
            // macOS reports 0xFFFF for unbound symbolic hotkeys.
            guard keyCode != UInt32(UInt16.max) else { continue }
            let modifiers = ShortcutKeyCombo.modifiers(fromCarbon: modifiersNum.uint32Value)
            guard !modifiers.isEmpty else { continue }
            enabled.insert(ShortcutKeyCombo(keyCode: keyCode, modifiers: modifiers))
        }
        return enabled
    }

    /// Layer 1 check: compares against the reserved macOS table plus enabled symbolic hotkeys.
    static func systemConflict(
        for combo: ShortcutKeyCombo,
        enabledSymbolicHotKeys symbolicHotKeys: Set<ShortcutKeyCombo>? = nil
    ) -> ShortcutConflictKind? {
        if let labelKey = reservedSystemShortcuts[combo] {
            return .macOSSystem(labelKey: labelKey, glyphs: combo.glyphString)
        }
        let activeSymbolic = symbolicHotKeys ?? enabledSymbolicHotKeys()
        if activeSymbolic.contains(combo) {
            return .macOSSystem(labelKey: "macOS System Shortcut", glyphs: combo.glyphString)
        }
        return nil
    }

    /// Layer 2 check: interprets a `RegisterEventHotKey` return status.
    static func registrationConflict(for status: OSStatus) -> ShortcutConflictKind? {
        status == noErr ? nil : .occupiedByAnotherApp(status: status)
    }

    /// Combined Layer 1 + Layer 2 warnings for a single shortcut action.
    static func conflicts(
        for combo: ShortcutKeyCombo,
        registrationStatus: OSStatus = noErr,
        enabledSymbolicHotKeys symbolicHotKeys: Set<ShortcutKeyCombo>? = nil
    ) -> [ShortcutConflictKind] {
        var result: [ShortcutConflictKind] = []
        if let sys = systemConflict(for: combo, enabledSymbolicHotKeys: symbolicHotKeys) {
            result.append(sys)
        }
        if let reg = registrationConflict(for: registrationStatus) {
            result.append(reg)
        }
        return result
    }
}
