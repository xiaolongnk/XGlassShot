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
    func updateNSView(_ nsView: SizingView, context: Context) {}

    final class SizingView: NSView {
        private weak var configuredWindow: NSWindow?
        private var resizeObserver: NSObjectProtocol?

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

            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
            resizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: .main
            ) { [weak self, weak window] _ in
                guard let self, let window else { return }
                self.centerTrafficLights(in: window)
            }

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
                self.centerTrafficLights(in: window)
            }
        }

        deinit {
            if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
        }

        /// Vertically centers the native traffic lights in the 54pt top bar.
        private func centerTrafficLights(in window: NSWindow) {
            let barHeight = CompactWindowSizing.topBarHeight
            guard let close = window.standardWindowButton(.closeButton),
                  let mini = window.standardWindowButton(.miniaturizeButton),
                  let zoom = window.standardWindowButton(.zoomButton),
                  let titlebar = close.superview,
                  let container = titlebar.superview else { return }
            let width = container.frame.width
            let parentHeight = container.superview?.bounds.height ?? window.frame.height
            container.frame = NSRect(x: 0, y: parentHeight - barHeight, width: width, height: barHeight)
            titlebar.frame = NSRect(x: 0, y: 0, width: width, height: barHeight)
            let y = (barHeight - close.frame.height) / 2
            close.setFrameOrigin(NSPoint(x: 18, y: y))
            mini.setFrameOrigin(NSPoint(x: 41, y: y))
            zoom.setFrameOrigin(NSPoint(x: 64, y: y))
        }
    }
}
