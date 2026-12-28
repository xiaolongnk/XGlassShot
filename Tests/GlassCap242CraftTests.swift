import XCTest
import CoreGraphics
import ImageIO
import Carbon.HIToolbox
@testable import CaptureCore

final class GlassCap242CraftTests: XCTestCase {
    // MARK: - R1: Backdrop Fill Opacity Mapping

    func testBackdropFillOpacityMappingAndClamping() {
        XCTAssertEqual(GlassCapBackdropOpacity.defaultTransparency, 0.45, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 0.0), 1.0, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 0.45), 0.2475, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 0.8), 0.09, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 1.0), 0.0, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 0.0001), 0.449955, accuracy: 0.0001)

        // Out-of-range clamp behavior
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: -0.5), 1.0, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: 1.5), 0.0, accuracy: 0.0001)

        // Non-finite values fall back safely to default transparency (0.45 -> 0.2475 tint)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: .nan), 0.2475, accuracy: 0.0001)
        XCTAssertEqual(GlassCapBackdropOpacity.backdropFillOpacity(forTransparency: .infinity), 0.2475, accuracy: 0.0001)
    }

    // MARK: - R1: Transparent squircle app icon assets

    private struct IconContents: Decodable {
        struct Image: Decodable {
            let filename: String
            let idiom: String
            let scale: String
            let size: String
        }
        let images: [Image]
    }

    private struct PNGInfo {
        let width: Int
        let height: Int
        let colorType: UInt8
    }

    private func pngInfo(_ url: URL) throws -> PNGInfo {
        let data = try Data(contentsOf: url)
        XCTAssertGreaterThanOrEqual(data.count, 26)
        XCTAssertEqual(Array(data.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        func int32(_ offset: Int) -> Int {
            data[offset..<(offset + 4)].reduce(0) { ($0 << 8) | Int($1) }
        }
        return PNGInfo(width: int32(16), height: int32(20), colorType: data[25])
    }

    private func cornerAlpha(_ url: URL) throws -> UInt8 {
        let data = try Data(contentsOf: url)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let corner = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1)))
        var pixels = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixels[3]
    }

    func testAppIconAssetCatalogueUsesTransparentSquircleMaster() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let set = root.appendingPathComponent("XGlassShot/Assets.xcassets/AppIcon.appiconset")
        let contents = try JSONDecoder().decode(
            IconContents.self,
            from: try Data(contentsOf: set.appendingPathComponent("Contents.json"))
        )
        XCTAssertEqual(contents.images.count, 10)

        var referenced = Set<String>()
        for image in contents.images {
            XCTAssertTrue(referenced.insert(image.filename).inserted, "Duplicate filename \(image.filename)")
            let url = set.appendingPathComponent(image.filename)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "Missing \(image.filename)")
            let info = try pngInfo(url)
            let points = try XCTUnwrap(Int(image.size.split(separator: "x").first ?? ""))
            let scale = try XCTUnwrap(Int(image.scale.replacingOccurrences(of: "x", with: "")))
            XCTAssertEqual(info.width, points * scale, image.filename)
            XCTAssertEqual(info.height, points * scale, image.filename)
            XCTAssertEqual(info.colorType, 6, "\(image.filename) must preserve RGBA transparency")
        }

        let files = Set(try FileManager.default.contentsOfDirectory(atPath: set.path))
        XCTAssertEqual(files, referenced.union(["Contents.json"]), "No stale/unreferenced icon files allowed")

        let masterURL = root.appendingPathComponent("icons/GlassCapIcon.png")
        let master = try pngInfo(masterURL)
        XCTAssertEqual(master.width, 1024)
        XCTAssertEqual(master.height, 1024)
        XCTAssertEqual(master.colorType, 6)
        XCTAssertEqual(try cornerAlpha(masterURL), 0, "Master squircle must have a transparent corner")
        XCTAssertEqual(try cornerAlpha(set.appendingPathComponent("icon_16x16.png")), 0)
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
