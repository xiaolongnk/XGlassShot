import XCTest
import AppKit
@testable import CaptureCore

@MainActor
final class GlassCap23FeatureTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suite = "GlassCap23FeatureTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func makeStore(
        defaults: UserDefaults,
        pasteboard: NSPasteboard,
        fileURL: URL
    ) -> ClipboardHistoryStore {
        ClipboardHistoryStore(
            fileURL: fileURL,
            defaults: defaults,
            pasteboard: pasteboard,
            startMonitoring: false
        )
    }

    private func makePasteboard() -> (NSPasteboard, String) {
        let name = "GlassCap23Tests.\(UUID().uuidString)"
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(name))
        pasteboard.clearContents()
        return (pasteboard, name)
    }

    // MARK: - Sidebar visibility preferences

    func testSidebarVisibilityDefaultsOnAndPersistsAcrossRelaunch() {
        let suite = "GlassCap23SidebarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        XCTAssertEqual(GlassCapPreferences.showHistorySidebarKey, "showHistorySidebar")
        XCTAssertEqual(GlassCapPreferences.showClipboardSidebarKey, "showClipboardSidebar")
        XCTAssertTrue(GlassCapPreferences.showHistorySidebar(in: defaults))
        XCTAssertTrue(GlassCapPreferences.showClipboardSidebar(in: defaults))

        GlassCapPreferences.setShowHistorySidebar(false, in: defaults)
        GlassCapPreferences.setShowClipboardSidebar(false, in: defaults)

        // A fresh defaults instance for the same suite simulates an app relaunch.
        let relaunched = UserDefaults(suiteName: suite)!
        XCTAssertFalse(GlassCapPreferences.showHistorySidebar(in: relaunched))
        XCTAssertFalse(GlassCapPreferences.showClipboardSidebar(in: relaunched))
        // AppStorage reads the same raw keys.
        XCTAssertEqual(relaunched.object(forKey: GlassCapPreferences.showHistorySidebarKey) as? Bool, false)
        XCTAssertEqual(relaunched.object(forKey: GlassCapPreferences.showClipboardSidebarKey) as? Bool, false)

        GlassCapPreferences.setShowHistorySidebar(true, in: relaunched)
        XCTAssertTrue(GlassCapPreferences.showHistorySidebar(in: relaunched))
        XCTAssertFalse(GlassCapPreferences.showClipboardSidebar(in: relaunched))
        relaunched.removePersistentDomain(forName: suite)
    }

    func testSidebarVisibilityIndependentAcrossNewCaptures() {
        let suite = "GlassCap23SidebarTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)

        GlassCapPreferences.setShowHistorySidebar(false, in: defaults)
        XCTAssertFalse(GlassCapPreferences.showHistorySidebar(in: defaults))
        XCTAssertTrue(GlassCapPreferences.showClipboardSidebar(in: defaults))

        // Recording unrelated preferences/captures must not reset sidebar choice.
        GlassCapPreferences.setTextClipboardLimit(500, in: defaults)
        XCTAssertFalse(GlassCapPreferences.showHistorySidebar(in: defaults))
        XCTAssertEqual(GlassCapPreferences.textClipboardLimit(in: defaults), 500)
        defaults.removePersistentDomain(forName: suite)
    }

    // MARK: - Single-click copy preference

    func testClickHistoryToCopyDefaultsOnAndPersistsOff() {
        let defaults = makeDefaults()
        XCTAssertTrue(GlassCapPreferences.clickHistoryToCopy(in: defaults))

        GlassCapPreferences.setClickHistoryToCopy(false, in: defaults)
        XCTAssertFalse(GlassCapPreferences.clickHistoryToCopy(in: defaults))

        GlassCapPreferences.setClickHistoryToCopy(true, in: defaults)
        XCTAssertTrue(GlassCapPreferences.clickHistoryToCopy(in: defaults))
    }

    func testSelectHistoryItemCopiesOnlyWhenPreferenceEnabled() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("glasscap-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let imageURL = tempDir.appendingPathComponent("sample.png")
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let png = bitmap.representation(using: .png, properties: [:])!
        try png.write(to: imageURL)

        let defaults = makeDefaults()
        let manager = ClipboardRegisterManager(defaults: defaults)
        manager.addEntry(imageURL: imageURL)
        XCTAssertTrue(manager.history.entries.contains { $0.url == imageURL })

        let (pasteboard, pasteboardName) = makePasteboard()
        defer { NSPasteboard(name: NSPasteboard.Name(pasteboardName)).releaseGlobally() }
        pasteboard.clearContents()

        let copiedDisabled = manager.selectHistoryItem(
            imageURL,
            copyImmediately: false,
            to: pasteboard
        )
        XCTAssertFalse(copiedDisabled)
        XCTAssertNil(pasteboard.string(forType: .string))

        let copiedEnabled = manager.selectHistoryItem(
            imageURL,
            copyImmediately: true,
            to: pasteboard
        )
        XCTAssertTrue(copiedEnabled)
        XCTAssertNotNil(pasteboard.data(forType: .tiff) ?? pasteboard.data(forType: .png))
    }

    // MARK: - Text clipboard history store (200+ configurable)

    func testClipboardHistoryPersistsDeduplicatesAndCapsAt200ByDefault() {
        let defaults = makeDefaults()
        let (pasteboard, pasteboardName) = makePasteboard()
        defer { NSPasteboard(name: NSPasteboard.Name(pasteboardName)).releaseGlobally() }
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("glasscap-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = makeStore(defaults: defaults, pasteboard: pasteboard, fileURL: fileURL)
        XCTAssertEqual(store.maxItems, 200)

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        for index in 0..<230 {
            store.record(text: "clip-\(index)", at: base.addingTimeInterval(Double(index)))
        }
        XCTAssertEqual(store.entries.count, 200)
        XCTAssertEqual(store.entries.first?.text, "clip-229")
        XCTAssertEqual(store.entries.last?.text, "clip-30")

        // Exact duplicates move to the front without growing history.
        store.record(text: "clip-100", at: base.addingTimeInterval(500))
        XCTAssertEqual(store.entries.count, 200)
        XCTAssertEqual(store.entries.first?.text, "clip-100")
        XCTAssertEqual(store.entries.filter { $0.text == "clip-100" }.count, 1)

        // Reload from disk: all entries survive a fresh store instance.
        let restored = makeStore(defaults: defaults, pasteboard: pasteboard, fileURL: fileURL)
        XCTAssertEqual(restored.entries.count, 200)
        XCTAssertEqual(restored.entries.first?.text, "clip-100")
        XCTAssertEqual(restored.entries.map(\.id), store.entries.map(\.id))
    }

    func testClipboardHistoryConfigurableLimitAndClearAll() {
        let defaults = makeDefaults()
        let (pasteboard, pasteboardName) = makePasteboard()
        defer { NSPasteboard(name: NSPasteboard.Name(pasteboardName)).releaseGlobally() }
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("glasscap-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let store = makeStore(defaults: defaults, pasteboard: pasteboard, fileURL: fileURL)
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        for index in 0..<260 {
            store.record(text: "item-\(index)", at: base.addingTimeInterval(Double(index)))
        }
        XCTAssertEqual(store.entries.count, 200)

        store.setMaxItems(100)
        XCTAssertEqual(store.maxItems, 100)
        XCTAssertEqual(store.entries.count, 100)
        XCTAssertEqual(store.entries.last?.text, "item-160")
        XCTAssertEqual(GlassCapPreferences.textClipboardLimit(in: defaults), 100)

        store.setMaxItems(500)
        XCTAssertEqual(store.maxItems, 500)
        store.clearAll()
        XCTAssertTrue(store.entries.isEmpty)

        let restored = makeStore(defaults: defaults, pasteboard: pasteboard, fileURL: fileURL)
        XCTAssertEqual(restored.maxItems, 500)
        XCTAssertTrue(restored.entries.isEmpty)
    }

    func testClipboardMonitorCapturesPlainTextSkipsConcealedAndDoesNotRecaptureCopies() {
        let defaults = makeDefaults()
        let (pasteboard, pasteboardName) = makePasteboard()
        defer { NSPasteboard(name: NSPasteboard.Name(pasteboardName)).releaseGlobally() }
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("glasscap-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let store = makeStore(defaults: defaults, pasteboard: pasteboard, fileURL: fileURL)

        pasteboard.clearContents()
        pasteboard.setString("hello world", forType: .string)
        store.pollPasteboard()
        XCTAssertEqual(store.entries.map(\.text), ["hello world"])

        // Password-manager concealed marker is ignored.
        pasteboard.clearContents()
        pasteboard.setString("super-secret", forType: .string)
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        store.pollPasteboard()
        XCTAssertEqual(store.entries.map(\.text), ["hello world"])

        // Whitespace-only text is ignored.
        pasteboard.clearContents()
        pasteboard.setString("   \n\t", forType: .string)
        store.pollPasteboard()
        XCTAssertEqual(store.entries.map(\.text), ["hello world"])

        // Copying an entry back to the pasteboard must not duplicate it.
        let entry = store.entries[0]
        XCTAssertTrue(store.copyToPasteboard(entry))
        store.pollPasteboard()
        XCTAssertEqual(store.entries.map(\.text), ["hello world"])
        XCTAssertEqual(pasteboard.string(forType: .string), "hello world")
    }

    func testClipboardPinningKeepsEntryAboveUnpinnedAndDeletionPersists() {
        let defaults = makeDefaults()
        let (pasteboard, pasteboardName) = makePasteboard()
        defer { NSPasteboard(name: NSPasteboard.Name(pasteboardName)).releaseGlobally() }
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("glasscap-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let store = makeStore(defaults: defaults, pasteboard: pasteboard, fileURL: fileURL)

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        store.record(text: "first", at: base)
        store.record(text: "second", at: base.addingTimeInterval(1))
        let firstID = store.entries.first { $0.text == "first" }!.id
        store.togglePin(firstID)
        XCTAssertEqual(store.entries.first?.text, "first")
        XCTAssertTrue(store.entries.first?.isPinned == true)

        store.remove(firstID)
        XCTAssertEqual(store.entries.map(\.text), ["second"])
    }

    // MARK: - Record MOV / GIF shortcut defaults

    func testRecordShortcutDefaultsAreDistinctFromScreenshot() {
        let screenshot = AppShortcut.captureScreenshot.defaultCombo
        let mov = AppShortcut.captureZone.defaultCombo
        let gif = AppShortcut.captureGIF.defaultCombo

        XCTAssertEqual(screenshot, .init(key: "2", modifiers: [.command, .shift]))
        XCTAssertEqual(mov, .init(key: "4", modifiers: [.command, .shift]))
        XCTAssertEqual(gif, .init(key: "5", modifiers: [.command, .shift]))
        XCTAssertNotEqual(screenshot, mov)
        XCTAssertNotEqual(screenshot, gif)
        XCTAssertNotEqual(mov, gif)

        XCTAssertEqual(AppShortcut.captureZone.titleKey, "Record MOV")
        XCTAssertEqual(AppShortcut.captureGIF.titleKey, "Record GIF")
        XCTAssertTrue(AppShortcut.allCases.contains(.captureScreenshot))
        XCTAssertTrue(AppShortcut.allCases.contains(.captureZone))
        XCTAssertTrue(AppShortcut.allCases.contains(.captureGIF))
    }

    // MARK: - Onboarding persistence

    func testOnboardingCompletionPersists() {
        let defaults = makeDefaults()
        XCTAssertFalse(GlassCapPreferences.hasCompletedOnboarding(in: defaults))
        GlassCapPreferences.setOnboardingCompleted(true, in: defaults)
        XCTAssertTrue(GlassCapPreferences.hasCompletedOnboarding(in: defaults))
    }
}
