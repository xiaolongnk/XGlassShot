import SwiftUI
import AppKit

/// Configures the frameless luminous window and keeps it large enough to
/// contain its native dialogs while matching the v3 prototype's 860×620 frame.
struct CompactWindowSizing: NSViewRepresentable {
    static let minimumSize = NSSize(width: 620, height: 520)
    static let defaultSize = NSSize(width: 860, height: 620)
    static let maximumSize = NSSize(width: 1200, height: 900)
    static let topBarHeight: CGFloat = 54

    func makeNSView(context: Context) -> SizingView { SizingView() }
    func updateNSView(_ nsView: SizingView, context: Context) {
        // SwiftUI re-evaluates this view on theme/appearance updates, which can
        // make AppKit rebuild its titlebar; re-pin the traffic lights.
        nsView.refreshTrafficLights()
    }

    final class SizingView: NSView {
        private weak var configuredWindow: NSWindow?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window !== configuredWindow else { return }
            configuredWindow = window
            window.identifier = NSUserInterfaceItemIdentifier("GlassCapMainWindow")
            window.tabbingMode = .disallowed
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.titlebarSeparatorStyle = .none
            window.isMovableByWindowBackground = false
            window.contentMinSize = CompactWindowSizing.minimumSize
            window.contentMaxSize = CompactWindowSizing.maximumSize

            installObservers(for: window)

            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                // SwiftUI may replace its provisional identifier during attachment.
                window.identifier = NSUserInterfaceItemIdentifier("GlassCapMainWindow")
                window.styleMask.insert(.fullSizeContentView)
                let top = window.frame.maxY
                window.setContentSize(CompactWindowSizing.defaultSize)
                var frame = window.frame
                frame.origin.y = top - frame.height
                if let screen = window.screen {
                    frame.origin.x = max(screen.visibleFrame.minX, min(frame.minX, screen.visibleFrame.maxX - frame.width))
                    frame.origin.y = max(screen.visibleFrame.minY, min(frame.minY, screen.visibleFrame.maxY - frame.height))
                }
                window.setFrame(frame, display: true)
                self.refreshTrafficLights()
            }
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            DispatchQueue.main.async { [weak self] in self?.refreshTrafficLights() }
        }

        deinit {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
        }

        /// Re-pins whenever AppKit re-lays out or re-creates its titlebar chrome.
        private func installObservers(for window: NSWindow) {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            let center = NotificationCenter.default
            let windowEvents: [Notification.Name] = [
                NSWindow.didResizeNotification,
                NSWindow.didMoveNotification,
                NSWindow.didBecomeKeyNotification,
                NSWindow.didBecomeMainNotification,
                NSWindow.didDeminiaturizeNotification,
                NSWindow.didChangeScreenNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didUpdateNotification
            ]
            for name in windowEvents {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    self?.refreshTrafficLights()
                })
            }
            observers.append(center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: NSApplication.shared, queue: .main
            ) { [weak self] _ in
                self?.refreshTrafficLights()
            })
        }

        /// Public entry point used by SwiftUI updates and AppKit notifications.
        func refreshTrafficLights() {
            guard let window = configuredWindow ?? window else { return }
            centerTrafficLights(in: window)
        }

        /// Vertically centers the native traffic lights in the 54pt top bar.
        /// AppKit can restore its default 32pt titlebar container after key/main,
        /// move, theme, or appearance updates, so re-apply the container, titlebar,
        /// and button frames whenever any of them drift from the target geometry.
        private func centerTrafficLights(in window: NSWindow) {
            guard !window.styleMask.contains(.fullScreen),
                  let close = window.standardWindowButton(.closeButton),
                  let mini = window.standardWindowButton(.miniaturizeButton),
                  let zoom = window.standardWindowButton(.zoomButton),
                  let titlebar = close.superview,
                  let container = titlebar.superview,
                  let themeFrame = container.superview else { return }

            let barHeight = CompactWindowSizing.topBarHeight
            let width = themeFrame.bounds.width
            let containerFrame = NSRect(x: 0, y: themeFrame.bounds.height - barHeight, width: width, height: barHeight)
            let titlebarFrame = NSRect(x: 0, y: 0, width: width, height: barHeight)
            let buttonY = (barHeight - close.frame.height) / 2
            let closeFrame = NSRect(x: 18, y: buttonY, width: close.frame.width, height: close.frame.height)
            let miniFrame = NSRect(x: 41, y: buttonY, width: mini.frame.width, height: mini.frame.height)
            let zoomFrame = NSRect(x: 64, y: buttonY, width: zoom.frame.width, height: zoom.frame.height)

            let differs = !container.frame.equalTo(containerFrame)
                || !titlebar.frame.equalTo(titlebarFrame)
                || !close.frame.equalTo(closeFrame)
                || !mini.frame.equalTo(miniFrame)
                || !zoom.frame.equalTo(zoomFrame)
            guard differs else { return }

            NSAnimationContext.beginGrouping()
            NSAnimationContext.current.duration = 0
            NSAnimationContext.current.allowsImplicitAnimation = false
            if !container.frame.equalTo(containerFrame) { container.frame = containerFrame }
            if !titlebar.frame.equalTo(titlebarFrame) { titlebar.frame = titlebarFrame }
            if !close.frame.equalTo(closeFrame) { close.frame = closeFrame }
            if !mini.frame.equalTo(miniFrame) { mini.frame = miniFrame }
            if !zoom.frame.equalTo(zoomFrame) { zoom.frame = zoomFrame }
            NSAnimationContext.endGrouping()
        }
    }
}
