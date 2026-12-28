import XCTest
import Carbon.HIToolbox
@testable import CaptureCore

final class GlassCap242CraftTests: XCTestCase {
    // MARK: - R1: Backdrop Fill Opacity Mapping

    func testBackdropFillOpacityMappingAndClamping() {
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 0.0), 1.0, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 0.35), 0.65, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 0.8), 0.20, accuracy: 0.0001)

        // Out-of-range clamp behavior
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: -0.5), 1.0, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 1.5), 0.20, accuracy: 0.0001)

        // Non-finite values fall back safely to default transparency (0.35 -> 0.65 fill)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: .nan), 0.65, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: .infinity), 0.65, accuracy: 0.0001)
    }

    // MARK: - R2: Layer 1 macOS System Hotkey Detection

    func testSystemHotkeyConflictsDetectedForReservedShortcuts() {
        let cmdShift4 = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_4), modifiers: [.command, .shift])
        XCTAssertEqual(
            ShortcutConflictDetector.systemConflict(for: cmdShift4, enabledSymbolicHotKeys: []),
            .macOSSystem(labelKey: "macOS Screenshot", glyphs: "⇧⌘4")
        )

        let cmdShift5 = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_5), modifiers: [.command, .shift])
        XCTAssertEqual(
            ShortcutConflictDetector.systemConflict(for: cmdShift5, enabledSymbolicHotKeys: []),
            .macOSSystem(labelKey: "macOS Screen Recording", glyphs: "⇧⌘5")
        )

        let cmdSpace = ShortcutKeyCombo(keyCode: UInt32(kVK_Space), modifiers: [.command])
        XCTAssertEqual(
            ShortcutConflictDetector.systemConflict(for: cmdSpace, enabledSymbolicHotKeys: []),
            .macOSSystem(labelKey: "Spotlight", glyphs: "⌘Space")
        )

        let ctrlCmdQ = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_Q), modifiers: [.command, .control])
        XCTAssertEqual(
            ShortcutConflictDetector.systemConflict(for: ctrlCmdQ, enabledSymbolicHotKeys: []),
            .macOSSystem(labelKey: "Lock Screen", glyphs: "⌃⌘Q")
        )

        let cmdQ = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_Q), modifiers: [.command])
        XCTAssertEqual(
            ShortcutConflictDetector.systemConflict(for: cmdQ, enabledSymbolicHotKeys: []),
            .macOSSystem(labelKey: "Quit App", glyphs: "⌘Q")
        )
    }

    func testSafeShortcutHasNoSystemConflict() {
        let cmdShift2 = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_2), modifiers: [.command, .shift])
        XCTAssertNil(ShortcutConflictDetector.systemConflict(for: cmdShift2, enabledSymbolicHotKeys: []))

        let ctrlShiftQ = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_Q), modifiers: [.control, .shift])
        XCTAssertNil(ShortcutConflictDetector.systemConflict(for: ctrlShiftQ, enabledSymbolicHotKeys: []))
    }

    func testDynamicSymbolicHotKeyTriggersLayer1Warning() {
        let customSymbolic = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_L), modifiers: [.command, .shift])
        XCTAssertNil(ShortcutConflictDetector.systemConflict(for: customSymbolic, enabledSymbolicHotKeys: []))
        XCTAssertEqual(
            ShortcutConflictDetector.systemConflict(for: customSymbolic, enabledSymbolicHotKeys: [customSymbolic]),
            .macOSSystem(labelKey: "macOS System Shortcut", glyphs: "⇧⌘L")
        )
    }

    // MARK: - R2: Layer 2 Runtime Hotkey Registration Failure

    func testRegistrationFailurePublishesOccupancyConflict() {
        let cmdShift2 = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_2), modifiers: [.command, .shift])
        XCTAssertNil(ShortcutConflictDetector.registrationConflict(for: noErr))
        XCTAssertEqual(
            ShortcutConflictDetector.registrationConflict(for: OSStatus(eventHotKeyExistsErr)),
            .occupiedByAnotherApp(status: OSStatus(eventHotKeyExistsErr))
        )

        let combined = ShortcutConflictDetector.conflicts(
            for: cmdShift2,
            registrationStatus: OSStatus(eventHotKeyExistsErr),
            enabledSymbolicHotKeys: []
        )
        XCTAssertEqual(combined, [.occupiedByAnotherApp(status: OSStatus(eventHotKeyExistsErr))])
    }

    func testBothLayersCanBeReportedTogether() {
        let cmdShift4 = ShortcutKeyCombo(keyCode: UInt32(kVK_ANSI_4), modifiers: [.command, .shift])
        let combined = ShortcutConflictDetector.conflicts(
            for: cmdShift4,
            registrationStatus: OSStatus(eventHotKeyExistsErr),
            enabledSymbolicHotKeys: []
        )
        XCTAssertEqual(combined.count, 2)
        XCTAssertTrue(combined.contains(where: \.isSystemConflict))
        XCTAssertTrue(combined.contains(where: \.isOccupancyConflict))
    }
}
