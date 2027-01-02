//
//  StatusBarManager.swift
//  GlassCap
//
//  Created by rex on 2026/1/17.
//

import AppKit
import SwiftUI

@available(macOS 12.3, *)
@MainActor
class StatusBarManager: NSObject, NSMenuDelegate {
    static let shared = StatusBarManager()
    private var statusItem: NSStatusItem?
    private var showWindowItem: NSMenuItem?
    private var copyTextItem: NSMenuItem?
    private var beautifyItem: NSMenuItem?
    private var screenshotItem: NSMenuItem?
    private var delayedItems: [(seconds: Int, key: String, item: NSMenuItem)] = []
    private var recentCapturesMenuItem: NSMenuItem?
    private var recoveryItem: NSMenuItem?
    private var quitItem: NSMenuItem?

    override init() {
        super.init()
        setupStatusItem()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "camera.aperture", accessibilityDescription: "LumiCat")
        }
        setupMenu()
    }

    private func setupMenu() {
        let menu = NSMenu()
        menu.delegate = self

        let showItem = NSMenuItem(title: "", action: #selector(showWindow), keyEquivalent: "s")
        showItem.target = self
        menu.addItem(showItem)
        showWindowItem = showItem

        menu.addItem(NSMenuItem.separator())

        let copyItem = NSMenuItem(title: "", action: #selector(captureAndCopyText), keyEquivalent: "")
        copyItem.target = self
        menu.addItem(copyItem)
        copyTextItem = copyItem

        let beautify = NSMenuItem(title: "", action: #selector(captureAndBeautify), keyEquivalent: "")
        beautify.target = self
        menu.addItem(beautify)
        beautifyItem = beautify

        let screenshot = NSMenuItem(title: "", action: #selector(captureScreenshot), keyEquivalent: "")
        screenshot.target = self
        menu.addItem(screenshot)
        screenshotItem = screenshot

        delayedItems.removeAll()
        for (seconds, key) in [(3, "Capture in 3 Seconds"), (5, "Capture in 5 Seconds")] {
            let item = NSMenuItem(title: "", action: #selector(captureDelayed(_:)), keyEquivalent: "")
            item.target = self
            item.tag = seconds
            menu.addItem(item)
            delayedItems.append((seconds, key, item))
        }

        menu.addItem(NSMenuItem.separator())

        let recentItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        recentItem.submenu = NSMenu()
        menu.addItem(recentItem)
        recentCapturesMenuItem = recentItem

        menu.addItem(NSMenuItem.separator())

        let recovery = NSMenuItem(title: "", action: #selector(showRecovery), keyEquivalent: "")
        recovery.target = self
        menu.addItem(recovery)
        recoveryItem = recovery

        menu.addItem(NSMenuItem.separator())

        let quit = NSMenuItem(title: "", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        quitItem = quit

        updateMenuTitles()
        statusItem?.menu = menu
    }

    private func updateMenuTitles() {
        showWindowItem?.title = "Show Window".localized
        copyTextItem?.title = "Capture → Copy Text".localized
        beautifyItem?.title = "Capture → Beautify".localized
        screenshotItem?.title = "Capture Screenshot".localized
        for entry in delayedItems {
            entry.item.title = entry.key.localized
        }
        let recentTitle = "Recent Captures".localized
        recentCapturesMenuItem?.title = recentTitle
        recentCapturesMenuItem?.submenu?.title = recentTitle
        recoveryItem?.title = "Recover Recordings…".localized
        quitItem?.title = "Quit".localized
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        updateMenuTitles()
        rebuildRecentCapturesSubmenu()
    }

    private func rebuildRecentCapturesSubmenu() {
        guard let recentItem = recentCapturesMenuItem,
              let submenu = recentItem.submenu else { return }
        submenu.removeAllItems()

        let entries = ClipboardRegisterManager.shared.entries
        guard !entries.isEmpty else {
            let emptyItem = NSMenuItem(title: "No recent captures".localized, action: nil, keyEquivalent: "")
            emptyItem.isEnabled = false
            submenu.addItem(emptyItem)
            return
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: LocalizationManager.shared.currentLanguage.rawValue)
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true

        for entry in entries {
            var title = formatter.string(from: entry.capturedAt)
            if let text = entry.copiedText, !text.isEmpty {
                let snippet = String(text.prefix(30)).replacingOccurrences(of: "\n", with: " ")
                title += " — \(snippet)"
            }

            let item = NSMenuItem(title: title, action: #selector(recentCaptureClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = entry.id
            item.image = entry.thumbnail.resized(to: NSSize(width: 32, height: 22))
            submenu.addItem(item)
        }
    }

    // MARK: - Actions

    @objc private func recentCaptureClicked(_ sender: NSMenuItem) {
        guard let entryID = sender.representedObject as? UUID else { return }
        ClipboardRegisterManager.shared.copyEntry(id: entryID)
    }

    @objc private func showWindow() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        NSWorkspace.shared.open(Bundle.main.bundleURL)
    }

    @objc private func captureAndCopyText() {
        OverlayManager.shared.showScreenshotOverlay(postAction: .copyText)
    }

    @objc private func captureAndBeautify() {
        OverlayManager.shared.showScreenshotOverlay(postAction: .beautify)
    }

    @objc private func captureScreenshot() {
        OverlayManager.shared.showScreenshotOverlay()
    }

    @objc private func captureDelayed(_ sender: NSMenuItem) {
        let delay = sender.tag
        OverlayManager.shared.showScreenshotOverlay(delaySeconds: delay)
    }

    @objc private func showRecovery() {
        do { NSWorkspace.shared.open(try StorageManager.shared.recoveryDirectory()) }
        catch {
            let alert = NSAlert(error: error)
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}
