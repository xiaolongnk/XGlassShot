import XCTest
@testable import CaptureCore

final class GlassCap241PolishTests: XCTestCase {
    private func makeDefaults() -> (UserDefaults, String) {
        let suite = "GlassCap241PolishTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (defaults, suite)
    }

    // MARK: - R1: default annotation tool + last-tool persistence

    func testDefaultAnnotationToolIsRectangleWhenNothingSaved() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(GlassCapPreferences.defaultAnnotationTool, .rectangle)
        XCTAssertNil(defaults.object(forKey: GlassCapPreferences.annotationToolKey))
        XCTAssertEqual(GlassCapPreferences.annotationTool(in: defaults), .rectangle)
    }

    func testLastAnnotationToolPersistsAcrossRelaunch() {
        let suite = "GlassCap241PolishTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.removePersistentDomain(forName: suite)

        GlassCapPreferences.setAnnotationTool(.arrow, in: defaults)
        XCTAssertEqual(defaults.string(forKey: GlassCapPreferences.annotationToolKey), "arrow")

        // Fresh instance reading the same suite models an app relaunch.
        let relaunched = UserDefaults(suiteName: suite)!
        XCTAssertEqual(GlassCapPreferences.annotationTool(in: relaunched), .arrow)

        for tool in AnnotationTool.allCases {
            GlassCapPreferences.setAnnotationTool(tool, in: relaunched)
            XCTAssertEqual(GlassCapPreferences.annotationTool(in: defaults), tool)
        }
    }

    func testUnknownStoredAnnotationToolFallsBackToRectangle() {
        let (defaults, suite) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set("not-a-tool", forKey: GlassCapPreferences.annotationToolKey)
        XCTAssertEqual(GlassCapPreferences.annotationTool(in: defaults), .rectangle)
    }

    // MARK: - R3: dynamic hover shortcut tooltip formatting

    func testDefaultShortcutGlyphsMatchDocumentedCombinations() {
        XCTAssertEqual(ShortcutTooltipFormatter.glyphs(for: AppShortcut.captureScreenshot.defaultCombo), "⇧⌘2")
        XCTAssertEqual(ShortcutTooltipFormatter.glyphs(for: AppShortcut.captureZone.defaultCombo), "⇧⌘4")
        XCTAssertEqual(ShortcutTooltipFormatter.glyphs(for: AppShortcut.captureGIF.defaultCombo), "⇧⌘5")
        XCTAssertEqual(ShortcutTooltipFormatter.glyphs(for: AppShortcut.toggleQuality.defaultCombo), "⌃⇧Q")
        XCTAssertEqual(ShortcutTooltipFormatter.glyphs(for: AppShortcut.changePrefix.defaultCombo), "⇧⌘L")
    }

    func testShortcutGlyphOrderIsCanonicalForAllModifiers() {
        let combo = AppShortcut.DefaultCombo(
            key: "k",
            modifiers: [.command, .shift, .option, .control]
        )
        XCTAssertEqual(ShortcutTooltipFormatter.glyphs(for: combo), "⌃⌥⇧⌘K")
    }

    func testCaptureTooltipsFollowLiveShortcutChanges() {
        XCTAssertEqual(
            ShortcutTooltipFormatter.tooltip(title: "Screenshot", shortcut: "⇧⌘2", customizeHint: true),
            "Screenshot (⇧⌘2) — Customize in Settings"
        )
        XCTAssertEqual(
            ShortcutTooltipFormatter.tooltip(title: "Record MOV", shortcut: "⇧⌘4"),
            "Record MOV (⇧⌘4)"
        )
        XCTAssertEqual(
            ShortcutTooltipFormatter.tooltip(title: "Record GIF", shortcut: "⇧⌘5"),
            "Record GIF (⇧⌘5)"
        )
        // A user-recorded combination is rendered verbatim by the live store.
        XCTAssertEqual(
            ShortcutTooltipFormatter.tooltip(title: "Screenshot", shortcut: "⌃⇧I", customizeHint: true),
            "Screenshot (⌃⇧I) — Customize in Settings"
        )
        XCTAssertEqual(
            ShortcutTooltipFormatter.tooltip(title: "Record GIF", shortcut: nil),
            "Record GIF (No shortcut)"
        )
    }

    func testAnnotationToolTooltipsUseNumberShortcutsAndLabels() {
        XCTAssertEqual(AnnotationTool.rectangle.helpText, "Rectangle (1)")
        XCTAssertEqual(AnnotationTool.ellipse.helpText, "Ellipse (2)")
        XCTAssertEqual(AnnotationTool.arrow.helpText, "Arrow (3)")
        XCTAssertEqual(AnnotationTool.freehand.helpText, "Freehand Pen (4)")
        XCTAssertEqual(AnnotationTool.text.helpText, "Text (5)")
        XCTAssertEqual(AnnotationTool.mosaic.helpText, "Mosaic (6)")

        XCTAssertEqual(ShortcutTooltipFormatter.tooltip(title: "Undo", shortcut: "⌘Z"), "Undo (⌘Z)")
        XCTAssertEqual(ShortcutTooltipFormatter.tooltip(title: "Cancel", shortcut: "Esc"), "Cancel (Esc)")
        XCTAssertEqual(ShortcutTooltipFormatter.tooltip(title: "Copy & Done", shortcut: "↩"), "Copy & Done (↩)")
    }
}
