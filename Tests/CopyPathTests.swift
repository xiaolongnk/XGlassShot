import XCTest
import AppKit
@testable import CaptureCore

final class CopyPathTests: XCTestCase {
    private var sourceDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("XGlassShot")
    }

    @MainActor
    func testCopyPathWritesExactPOSIXPathToPasteboard() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("copy-path-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("GlassCap capture 2026.png")
        try Data().write(to: file)

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("CopyPathTests-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("stale contents", forType: .string)

        XCTAssertTrue(CapturePathClipboard.copyPath(of: file, to: pasteboard))
        let copied = try XCTUnwrap(pasteboard.string(forType: .string))
        XCTAssertEqual(copied, file.path)
        XCTAssertTrue(copied.hasSuffix("/GlassCap capture 2026.png"))
        XCTAssertFalse(copied.contains("%20"), "Path must stay unescaped for terminal use")
        XCTAssertTrue(copied.hasPrefix("/"), "A copy-path result is an absolute POSIX path")
    }

    func testAbbreviatedPathUsesRealHomeOutsideSandboxContainer() {
        let home = URL(fileURLWithPath: "/Users/rex", isDirectory: true)
        let file = URL(fileURLWithPath: "/Users/rex/Pictures/kaoshi_20261218-172225-524-AC1EBC08.png")
        XCTAssertEqual(CapturePathClipboard.abbreviatedPath(of: file, home: home),
                       "~/Pictures/kaoshi_20261218-172225-524-AC1EBC08.png")
        XCTAssertEqual(CapturePathClipboard.abbreviatedPath(of: URL(fileURLWithPath: "/tmp/shot.png"), home: home),
                       "/tmp/shot.png")
        XCTAssertEqual(CapturePathClipboard.abbreviatedPath(of: home, home: home), "~")
        XCTAssertTrue(CapturePathClipboard.userHomeDirectory().path.hasPrefix("/"))
    }

    func testCopyPathExistsInEveryLocale() throws {
        let data = try Data(contentsOf: sourceDirectory.appendingPathComponent("Localizable.json"))
        let translations = try JSONDecoder().decode([String: [String: String]].self, from: data)
        XCTAssertEqual(translations.count, 10)
        for (language, strings) in translations {
            let value = try XCTUnwrap(strings["Copy Path"], "\(language) is missing Copy Path")
            XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           "\(language) has an empty Copy Path translation")
        }
    }
}
