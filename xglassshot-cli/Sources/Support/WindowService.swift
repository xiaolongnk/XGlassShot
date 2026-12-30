import CoreGraphics
import Foundation
import ScreenCaptureKit

enum WindowServiceError: LocalizedError {
    case conflictingSelectors
    case appNotFound(String)
    case windowNotFound(Int)
    case captureUnavailable(Int)

    var errorDescription: String? {
        switch self {
        case .conflictingSelectors:
            return "Use either --app or --window-id, not both."
        case .appNotFound(let app):
            return "No visible window found for app '\(app)'. Run `xglassshot windows` to list available windows."
        case .windowNotFound(let id):
            return "No visible normal app window with window_id \(id). Run `xglassshot windows` to list available windows."
        case .captureUnavailable(let id):
            return "Window \(id) is no longer available for capture. It may have closed or been minimized."
        }
    }
}

enum WindowService {
    /// Enumerates on-screen windows front-to-back from CGWindowList.
    static func candidates() -> [WindowCandidate] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var results: [WindowCandidate] = []
        results.reserveCapacity(list.count)
        for (index, entry) in list.enumerated() {
            guard let number = entry[kCGWindowNumber as String] as? Int,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let pid = entry[kCGWindowOwnerPID as String] as? Int,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else {
                continue
            }
            let owner = (entry[kCGWindowOwnerName as String] as? String) ?? ""
            let title = (entry[kCGWindowName as String] as? String) ?? ""
            let record = WindowRecord(
                window_id: number,
                app: owner,
                title: title,
                x: Int(rect.origin.x.rounded()),
                y: Int(rect.origin.y.rounded()),
                width: Int(rect.width.rounded()),
                height: Int(rect.height.rounded()),
                pid: pid
            )
            results.append(WindowCandidate(record: record, layer: layer, order: index))
        }
        return results
    }

    static func listWindows() -> [WindowRecord] {
        WindowMatcher.list(from: candidates())
    }

    static func resolve(app: String?, windowID: Int?) throws -> WindowRecord {
        if app != nil && windowID != nil { throw WindowServiceError.conflictingSelectors }
        let all = candidates()
        if let app {
            guard let match = WindowMatcher.match(app: app, in: all) else {
                throw WindowServiceError.appNotFound(app)
            }
            return match
        }
        if let windowID {
            guard let match = WindowMatcher.match(windowID: windowID, in: all) else {
                throw WindowServiceError.windowNotFound(windowID)
            }
            return match
        }
        throw WindowServiceError.appNotFound("")
    }

    /// Resolves `--app` (app name substring or bundle identifier) or
    /// `--window-id` against ScreenCaptureKit's shareable content, picking the
    /// target app's primary/largest visible normal window.
    @available(macOS 14.0, *)
    static func resolveForScreenCapture(app: String?, windowID: Int?) async throws -> WindowRecord {
        if app != nil && windowID != nil { throw WindowServiceError.conflictingSelectors }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let candidates = content.windows.enumerated().map { index, window -> ScreenCaptureWindowCandidate in
            let frame = window.frame
            let record = WindowRecord(
                window_id: Int(window.windowID),
                app: window.owningApplication?.applicationName ?? "",
                title: window.title ?? "",
                x: Int(frame.origin.x.rounded()),
                y: Int(frame.origin.y.rounded()),
                width: Int(frame.width.rounded()),
                height: Int(frame.height.rounded()),
                pid: Int(window.owningApplication?.processID ?? 0)
            )
            return ScreenCaptureWindowCandidate(
                record: record,
                bundleIdentifier: window.owningApplication?.bundleIdentifier ?? "",
                layer: window.windowLayer,
                order: index,
                isOnScreen: window.isOnScreen
            )
        }
        if let app {
            guard let match = ScreenCaptureWindowSelector.match(app: app, in: candidates) else {
                throw WindowServiceError.appNotFound(app)
            }
            return match
        }
        if let windowID {
            guard let match = ScreenCaptureWindowSelector.match(windowID: windowID, in: candidates) else {
                throw WindowServiceError.windowNotFound(windowID)
            }
            return match
        }
        throw WindowServiceError.appNotFound("")
    }

    /// Captures a single window at the requested pixels-per-point scale.
    @available(macOS 14.0, *)
    static func captureWindow(_ record: WindowRecord, scale: CGFloat) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let target = content.windows.first(where: { $0.windowID == CGWindowID(record.window_id) }) else {
            throw WindowServiceError.captureUnavailable(record.window_id)
        }
        let frame = target.frame
        let filter = SCContentFilter(desktopIndependentWindow: target)
        let config = SCStreamConfiguration()
        config.width = max(1, Int((frame.width * scale).rounded()))
        config.height = max(1, Int((frame.height * scale).rounded()))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        config.capturesAudio = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}
