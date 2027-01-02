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
    private var activeObserver: NSObjectProtocol?

    private init() {
        updatePermissionStatus()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updatePermissionStatus()
            }
        }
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

    static func isScreenCapturePermissionDenied(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == "com.apple.ScreenCaptureKit.SCStreamErrorDomain" && nsError.code == -3801
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }
}
