import Foundation
import AppKit
import CoreGraphics
import Combine
import ScreenCaptureKit

@available(macOS 10.15, *)
@MainActor
final class PermissionManager: ObservableObject {
    
    static let shared = PermissionManager()
    
    @Published private(set) var hasPermission: Bool = false
    
    private init() {
        updatePermissionStatus()
    }
    
    func canRecordScreen() -> Bool {
        return CGPreflightScreenCaptureAccess()
    }
    
    func checkLivePermission() async -> Bool {
        await liveCaptureContent() != nil
    }

    func liveCaptureContent() async -> SCShareableContent? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            hasPermission = true
            return content
        } catch {
            hasPermission = false
            return nil
        }
    }

    func updatePermissionStatus() {
        hasPermission = canRecordScreen()
    }
    
    func openSystemSettings() {
        if #available(macOS 13.0, *) {
            // macOS Ventura and later - use Settings app
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
            NSWorkspace.shared.open(url)
        } else {
            // macOS Monterey and earlier - use System Preferences
            let url = URL(fileURLWithPath: "/System/Library/PreferencePanes/Security.prefPane")
            NSWorkspace.shared.open(url)
        }
    }
}
