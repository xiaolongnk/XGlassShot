import AppKit
import AVKit
import Foundation

/// Keeps native AVKit playback controls out of the way while a translucent
/// modal surface (Settings sheet or Preferences popover) sits over the capture
/// preview. The dark floating player control bar would otherwise bleed through
/// the glass; the original style is restored as soon as the overlay dismisses.
@MainActor
final class PlaybackControlsGuard {
    static let shared = PlaybackControlsGuard()

    private struct SavedStyle {
        weak var view: AVPlayerView?
        let style: AVPlayerViewControlsStyle
    }

    private var settingsPresented = false
    private var preferencesPresented = false
    private var savedStyles: [ObjectIdentifier: SavedStyle] = [:]
    private var observers: [NSObjectProtocol] = []

    private var isSuppressing: Bool { settingsPresented || preferencesPresented }

    private init() {}

    func update(settingsPresented: Bool, preferencesPresented: Bool) {
        self.settingsPresented = settingsPresented
        self.preferencesPresented = preferencesPresented
        guard isSuppressing else {
            stopObserving()
            restoreControls()
            return
        }
        startObservingIfNeeded()
        suppressControls()
    }

    private func startObservingIfNeeded() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification,
            NSWindow.didDeminiaturizeNotification,
            NSWindow.didUpdateNotification
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.suppressControls() }
            })
        }
    }

    private func stopObserving() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }

    private func suppressControls() {
        guard isSuppressing else { return }
        savedStyles = savedStyles.filter { $0.value.view != nil }
        for window in NSApp.windows {
            guard let contentView = window.contentView else { continue }
            visit(contentView)
        }
    }

    private func visit(_ view: NSView) {
        if let playerView = view as? AVPlayerView {
            let id = ObjectIdentifier(playerView)
            if savedStyles[id]?.view == nil {
                savedStyles[id] = SavedStyle(view: playerView, style: playerView.controlsStyle)
            }
            if playerView.controlsStyle != .none {
                playerView.controlsStyle = .none
            }
        }
        for subview in view.subviews {
            visit(subview)
        }
    }

    private func restoreControls() {
        for (_, entry) in savedStyles {
            entry.view?.controlsStyle = entry.style
        }
        savedStyles.removeAll()
    }
}
